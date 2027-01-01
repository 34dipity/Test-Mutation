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

subtest 'a job waits in line while its first test runs' => sub {
    my $next_job = Test::Mutation::Scheduler->can('next_job');
    ok $next_job, 'the scheduler gives a job' or return;
    my $beside  = sub ( $test, $other ) { return 1 };
    my $offered = Test::Mutation::Scheduler::offer( Test::Mutation::Scheduler::start(), 't/a.t', 0 );
    my $state   = Test::Mutation::Scheduler::take( $offered->{state}, $beside )->{state};
    my @tests   = ( 't/a.t', 't/a.t', 't/b.t', undef );
    my $item    = 0;
    my $draw    = sub () { return @tests ? { test => shift @tests, item => ++$item } : () };

    my $idle = $next_job->( $state, $beside, $draw );
    is [ $idle->{item}, scalar @tests ], [ 3, 1 ], 'the first job with an idle test starts before the jobs that wait';
    my $waiting = $next_job->( $idle->{state}, $beside, $draw );
    is [ $waiting->{item}, scalar @tests ], [ 4, 0 ], 'a job without a test starts at once';
    my @later = map { $next_job->( $waiting->{state}, $beside, $draw ) } 1 .. 2;
    is [ map { $_->{item} } @later ], [ 1, 1 ], 'the line gives its first job, and a turn leaves the line of its state';
    my $final = $next_job->( $later[0]{state}, $beside, $draw );
    is $final->{item}, 2, 'the next job of the line follows';
    is $next_job->( $final->{state}, $beside, $draw ), undef, 'an empty line ends the jobs';
};

done_testing;
