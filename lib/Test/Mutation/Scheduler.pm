package Test::Mutation::Scheduler;
use v5.36;
use List::Util      ();
use Types::Standard qw(ArrayRef Bool CodeRef Dict HashRef Int Maybe Str);
use Type::Params    qw(signature_for);

our $VERSION = '0.001';

my $TICKET = Dict [ number => Int, test => Maybe [Str], alone => Bool ];
my $RUN    = Dict [ number => Int, test => Str, alone => Bool, overlapped => Bool ];
my $STATE  = Dict [
    issued  => Int,
    ready   => ArrayRef [$TICKET],
    running => ArrayRef [$RUN],
    apart   => ArrayRef [Str],
    drawn   => Int,
    line    => HashRef,
];

signature_for start => ( positional => [], returns => $STATE );

sub start () {
    return { issued => 0, ready => [], running => [], apart => [], drawn => 0, line => {} };
}

signature_for offer => (
    positional => [ $STATE, Maybe [Str], Bool ],
    returns    => Dict [ number => Int, state => $STATE ],
);

sub offer ( $state, $test, $alone ) {
    my $number = $state->{issued};
    my $ticket = { number => $number, test => $test, alone => $alone ? 1 : 0 };
    return {
        number => $number,
        state  => { %$state, issued => $number + 1, ready => [ $state->{ready}->@*, $ticket ] }
    };
}

signature_for take => (
    positional => [ $STATE, CodeRef ],
    returns    => Maybe [ Dict [ number => Int, state => $STATE ] ],
);

sub take ( $state, $beside ) {
    my $ticket = List::Util::first { _may_start( $state, $beside, $_ ) } $state->{ready}->@*;
    return if !$ticket;
    my $number = $ticket->{number};
    my %next   = ( %$state, ready => _without( $state->{ready}, $number ) );
    $next{running} = _begun( $state->{running}, $ticket ) if defined $ticket->{test};
    return { number => $number, state => \%next };
}

sub _may_start ( $state, $beside, $ticket ) {
    my ( $test, $alone ) = $ticket->@{qw(test alone)};
    return 1 if !defined $test;
    my ( $ready, $running ) = $state->@{qw(ready running)};
    my @others = _of_test( $test, $running );
    return 0 if !$alone && grep { $_->{alone} } @others, _of_test( $test, $ready );
    return 0 if @others && ( $alone || grep { $_ eq $test } $state->{apart}->@* );
    return !grep { !$beside->( $test, $_->{test} ) } @$running;
}

sub _of_test ( $test, $tasks ) {
    return grep { defined $_->{test} && $_->{test} eq $test } @$tasks;
}

sub _without ( $tasks, $number ) {
    return [ grep { $_->{number} != $number } @$tasks ];
}

sub _begun ( $running, $ticket ) {
    my %beside = map { $_->{number} => 1 } _of_test( $ticket->{test}, $running );
    my @others = map { $beside{ $_->{number} } ? { %$_, overlapped => 1 } : $_ } @$running;
    return [ @others, { %$ticket, overlapped => %beside ? 1 : 0 } ];
}

1;

__END__

=head1 NAME

Test::Mutation::Scheduler - decide which task of a measurement starts next

=head1 SYNOPSIS

    my $state   = Test::Mutation::Scheduler::start();
    my $offered = Test::Mutation::Scheduler::offer( $state, 't/a.t', 0 );
    my $taken   = Test::Mutation::Scheduler::take( $offered->{state}, sub ( $test, $other ) { return 1 } );

=head1 DESCRIPTION

A task is a run of a test or a compilation, and the scheduler knows it by its number.
The caller keeps the task of each number, starts it, and reports how it ended.
Each function returns a new state and leaves the state that it received.

=head1 FUNCTIONS

=head2 start

Returns the state before any task.

A state has the keys C<issued>, C<ready>, C<running>, C<apart>, C<drawn>, and C<line>.
C<issued> is the number of the next task, C<ready> holds the tasks that wait, and C<running> holds the tests that run.
C<apart> names each test that conflicted with itself.

=head2 offer

    my $offered = Test::Mutation::Scheduler::offer( $state, $test, $alone );

Returns the C<number> of a task that now waits behind the others, with the C<state>.
A compilation has no test.
A true C<$alone> marks the repeat of an overlapped failure.

=head2 take

    my $taken = Test::Mutation::Scheduler::take( $state, $beside );

Returns the C<number> of the first task that may start, with the C<state>.
It returns nothing when each task has to wait.

A compilation starts at once.
C<$beside> receives a test that waits and a test that runs, and a false answer keeps the first one waiting.
A run waits while a repeat of its test waits or runs, and a repeat waits until no other run of its test is left.
A test that conflicted with itself waits for its own run.

=cut
