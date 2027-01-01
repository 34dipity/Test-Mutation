package Test::Mutation::Scheduler;
use v5.36;
use Types::Standard qw(ArrayRef Bool Dict HashRef Int Maybe Str);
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

1;

__END__

=head1 NAME

Test::Mutation::Scheduler - decide which task of a measurement starts next

=head1 SYNOPSIS

    my $state   = Test::Mutation::Scheduler::start();
    my $offered = Test::Mutation::Scheduler::offer( $state, 't/a.t', 0 );

=head1 DESCRIPTION

A task is a run of a test or a compilation, and the scheduler knows it by its number.
The caller keeps the task of each number, starts it, and reports how it ended.
Each function returns a new state and leaves the state that it received.

=head1 FUNCTIONS

=head2 start

Returns the state before any task.

A state has the keys C<issued>, C<ready>, C<running>, C<apart>, C<drawn>, and C<line>.
C<issued> is the number of the next task, C<ready> holds the tasks that wait, and C<running> holds the tests that run.

=head2 offer

    my $offered = Test::Mutation::Scheduler::offer( $state, $test, $alone );

Returns the C<number> of a task that now waits behind the others, with the C<state>.
A compilation has no test.
A true C<$alone> marks the repeat of an overlapped failure.

=cut
