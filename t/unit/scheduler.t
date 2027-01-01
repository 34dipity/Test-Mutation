use v5.36;
use Test2::V0;

subtest 'each task gets the next number and waits behind the others' => sub {
    my $start = eval { require Test::Mutation::Scheduler; Test::Mutation::Scheduler::start() };
    is $start->{ready}, [], 'a scheduler starts without a task' or return;

    my $run     = Test::Mutation::Scheduler::offer( $start,            't/a.t', 0 );
    my $compile = Test::Mutation::Scheduler::offer( $run->{state},     undef,   0 );
    my $repeat  = Test::Mutation::Scheduler::offer( $compile->{state}, 't/a.t', 1 );
    is [ map { $_->{number} } $run, $compile, $repeat ], [ 0 .. 2 ], 'the numbers follow the order of the tasks';
    is $repeat->{state}{ready},
      [
        { number => 0, test => 't/a.t', alone => 0 },
        { number => 1, test => undef,   alone => 0 },
        { number => 2, test => 't/a.t', alone => 1 },
      ],
      'the tasks wait in the order of their numbers';
    is [ $start->{ready}, $compile->{state}{running} ], [ [], [] ],
      'an offer changes no earlier state and starts no task';
};

done_testing;
