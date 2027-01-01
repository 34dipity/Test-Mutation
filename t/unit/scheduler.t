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
    is $final->{item},                                 2,     'the next job of the line follows';
    is $next_job->( $final->{state}, $beside, $draw ), undef, 'an empty line ends the jobs';
};

subtest 'a pending repeat waits for the earlier runs and gives other work a turn' => sub {
    my $state = Test::Mutation::Scheduler::start();
    my $moved = sub ($step) { $state = $step->{state}; return $step };
    my $offer = sub (@task) { return $moved->( Test::Mutation::Scheduler::offer( $state, @task ) )->{number} };
    my $ended = sub (@end) { return $moved->( Test::Mutation::Scheduler::ended( $state, @end ) )->{action} };
    my $take  = sub () {
        my $step = Test::Mutation::Scheduler::take( $state, sub ( $test, $other ) { return 1 } );
        return $step ? $moved->($step)->{number} : 'none';
    };

    my ( $initial, $concurrent ) = map { $offer->( 't/a.t', 0 ) } 1 .. 2;
    is [ map { $take->() } 1 .. 2 ], [ $initial, $concurrent ], 'two runs of one test overlap';
    is $ended->( $initial, 'fail' ), 'again',                   'an overlapped failure asks for a repeat';
    my ( $waiting, $repeat, $compile, $other ) =
      map { $offer->(@$_) } [ 't/a.t', 0 ], [ 't/a.t', 1 ], [ undef, 0 ], [ 't/b.t', 0 ];
    is [ map { $take->() } 1 .. 3 ],    [ $compile, $other, 'none' ], 'a compilation and another test pass both runs';
    is $ended->( $concurrent, 'pass' ), 'record',                     'an overlapped run that passes keeps its result';
    is [ map { $take->() } 1 .. 2 ],    [ $repeat, 'none' ], 'the repeat starts alone, before a run that waited longer';
    is $ended->( $repeat, 'pass' ),     'conflict',          'a repeat that passes shows a conflict';
    my $last = $offer->( 't/a.t', 0 );
    is [ map { $take->() } 1 .. 2 ], [ $waiting, 'none' ], 'the test never overlaps itself again';
    is $ended->( $waiting, 'fail' ), 'record',             'a failure without an overlap keeps its result';
    is $take->(),                    $last,                'the next run of the test follows';
};

done_testing;
