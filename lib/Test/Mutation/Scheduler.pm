package Test::Mutation::Scheduler;
use v5.36;
use List::Util      ();
use Types::Standard qw(ArrayRef Bool CodeRef Defined Dict Enum HashRef Int Maybe Ref Str Tuple);
use Type::Params    qw(signature_for);

our $VERSION = '0.001';

my $TICKET = Dict [ number => Int, test => Maybe [Str], alone => Bool ];
my $RUN    = Dict [ number => Int, test => Str, alone => Bool, overlapped => Bool ];
my $CELL   = Tuple [ Dict [ place => Int, item => Defined ], Maybe [ Ref ['ARRAY'] ] ];
my $STATE  = Dict [
    issued  => Int,
    ready   => ArrayRef [$TICKET],
    running => ArrayRef [$RUN],
    apart   => ArrayRef [Str],
    drawn   => Int,
    line    => HashRef [ Dict [ front => $CELL, back => Maybe [$CELL] ] ],
];
my $RESULT = Enum [qw(pass fail timeout overflow)];
my $ACTION = Enum [qw(record again conflict)];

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

signature_for ended => (
    positional => [ $STATE, Int, $RESULT ],
    returns    => Dict [ action => $ACTION, state => $STATE ],
);

sub ended ( $state, $number, $result ) {
    my $run = List::Util::first { $_->{number} == $number } $state->{running}->@*;
    return { action => 'record', state => $state } if !$run;
    my $action = _action( $run, $result );
    my %next   = ( %$state, running => _without( $state->{running}, $number ) );
    $next{apart} = [ $state->{apart}->@*, $run->{test} ] if $action eq 'conflict';
    return { action => $action, state => \%next };
}

sub _action ( $run, $result ) {
    return $result eq 'pass' ? 'conflict' : 'record' if $run->{alone};
    return 'again' if $run->{overlapped} && ( $result eq 'fail' || $result eq 'timeout' );
    return 'record';
}

signature_for next_job => (
    positional => [ $STATE, CodeRef, CodeRef ],
    returns    => Maybe [ Dict [ item => Defined, state => $STATE ] ],
);

sub next_job ( $state, $beside, $draw ) {
    my $idle = sub ($test) {
        return !grep { $_->{test} eq $test || !$beside->( $test, $_->{test} ) } $state->{running}->@*;
    };
    my $waiting = List::Util::first { $idle->($_) } _in_order( $state->{line} );
    return _served( $state, $waiting ) if defined $waiting;
    my @drawn;
    while ( my $job = $draw->() ) {
        return { item => $job->{item}, state => _joined( $state, @drawn ) }
          if !defined $job->{test} || $idle->( $job->{test} );
        push @drawn, $job;
    }
    my $joined = _joined( $state, @drawn );
    my ($busy) = _in_order( $joined->{line} );
    return defined $busy ? _served( $joined, $busy ) : ();
}

sub _in_order ($line) {
    my @tests = sort { $line->{$a}{front}[0]{place} <=> $line->{$b}{front}[0]{place} } keys %$line;
    return @tests;
}

sub _joined ( $state, @drawn ) {
    my ( $place, %line ) = ( $state->{drawn}, $state->{line}->%* );
    for my $job (@drawn) {
        my $last  = { place => $place++, item => $job->{item} };
        my $queue = $line{ $job->{test} };
        $line{ $job->{test} } =
          $queue
          ? { %$queue, back => [ $last, $queue->{back} ] }
          : { front => [ $last, undef ], back => undef };
    }
    return { %$state, drawn => $place, line => \%line };
}

sub _served ( $state, $test ) {
    my %line   = $state->{line}->%*;
    my $queue  = delete $line{$test};
    my $others = _behind($queue);
    $line{$test} = $others if $others;
    return { item => $queue->{front}[0]{item}, state => { %$state, line => \%line } };
}

sub _behind ($queue) {
    my ( $front, $back ) = ( $queue->{front}[1], $queue->{back} );
    return { front => $front, back => $back } if $front;
    ( $front, $back ) = ( [ $back->[0], $front ], $back->[1] ) while $back;
    return $front && { front => $front, back => undef };
}

1;

__END__

=head1 NAME

Test::Mutation::Scheduler - decide which task of a measurement starts next

=head1 SYNOPSIS

    my $state   = Test::Mutation::Scheduler::start();
    my $offered = Test::Mutation::Scheduler::offer( $state, 't/a.t', 0 );
    my $taken   = Test::Mutation::Scheduler::take( $offered->{state}, sub ( $test, $other ) { return 1 } );
    my $ended   = Test::Mutation::Scheduler::ended( $taken->{state}, $taken->{number}, 'fail' );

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
C<line> holds the jobs that wait for their first test, and C<drawn> counts the jobs that joined it.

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

=head2 ended

    my $ended = Test::Mutation::Scheduler::ended( $state, $number, $result );

Returns the C<action> that follows the end of a task, with the C<state>.
C<$result> is C<pass>, C<fail>, C<timeout>, or C<overflow>, the end at the output limit.

C<again> asks for a repeat: another run of the same test overlapped this one, and either of them can have caused the failure or the timeout.
C<conflict> follows a repeat that passes, because its test fails only beside itself.
Any other result gives C<record>, the result of a repeat and of a compilation included.

=head2 next_job

    my $turn = Test::Mutation::Scheduler::next_job( $state, $beside, $draw );

Returns the C<item> of the job that starts next, with the C<state>, or nothing after the last job.
C<$draw> gives the next job of the inventory as a hash with its C<item> and its first C<test>, and nothing at the end.
The first test of a job without a test is undefined.

A job whose first test could start now beside every running test goes first.
A drawn job with a busy first test waits in line, and the line keeps the order of the inventory.
Only after the last draw does a job start beside a run of its own first test.

=cut
