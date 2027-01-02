use v5.36;
use Test2::V0;
use lib 't/lib';
use ModelTable;
use Test::Mutation::Scheduler;

sub fields ($text) {
    my %field = map { split /=/ } split q{ }, $text;
    $field{test} = undef if $field{test} eq q{-};
    return \%field;
}

sub letters ($word) {
    return $word eq q{-} ? () : split //, $word;
}

my $model = ModelTable::rows('t/unit/fixtures/scheduler-model.txt');
my ( $TICKET, $RUN, $JOB ) = map {
    +{ map { $_->[0] => fields( $_->[1] ) } $model->{$_}->@* }
} qw(ticket run job);
my ( $queues, $lines, $inventories ) = map { [ split /,/, $model->{$_}[0][0] ] } qw(queues lines inventories);
my %begun = map { ( "$_->[0] $_->[1]" => $_->[2] ) } $model->{begun}->@*;
my %ended = map { ( "$_->[0] $_->[1]" => [ $_->@[ 2, 3 ] ] ) } $model->{ended}->@*;

sub numbered ( $first, $of, @word ) {
    return [ map { +{ number => $first + $_, $of->{ $word[$_] }->%* } } keys @word ];
}

sub state_of ( $group, $queue, $apart ) {
    my @runs    = letters($group);
    my @tickets = letters($queue);
    return {
        Test::Mutation::Scheduler::start()->%*,
        issued  => @runs + @tickets,
        running => numbered( 0,            $RUN,    @runs ),
        ready   => numbered( scalar @runs, $TICKET, @tickets ),
        apart   => [ letters($apart) ],
    };
}

sub beside ($kept) {
    return sub ( $test, $other ) { return $kept ne "$test$other" };
}

sub others ( $tasks, $number ) {
    return [ grep { $_->{number} != $number } @$tasks ];
}

sub text_of_tasks ($tasks) {
    my @texts;
    for my $task (@$tasks) {
        push @texts, join q{ }, map { "$_=" . ( $task->{$_} // q{-} ) } sort keys %$task;
    }
    return join q{, }, @texts;
}

sub text_of ($state) {
    my ( $ready, $running ) = map { text_of_tasks( $state->{$_} ) } qw(ready running);
    return "issued $state->{issued}, ready ($ready), running ($running), apart (@{ $state->{apart} })";
}

sub started ( $group, $queue, $place, $before ) {
    return 'none' if $place eq q{-};
    my @runs    = letters($group);
    my $number  = @runs + $place - 1;
    my $ticket  = substr $queue, $place - 1, 1;
    my $running = numbered( 0, $RUN, letters( $begun{"$group $ticket"} ) );
    $running->[-1]{number} = $number if @$running > @runs;
    return "$number: " . text_of( { %$before, ready => others( $before->{ready}, $number ), running => $running } );
}

sub first_wrong_start ($take) {
    for my $row ( $model->{take}->@* ) {
        my ( $group, $apart, $schedule, $places ) = @$row;
        my @places = split //, $places;
        for my $at ( keys @$queues ) {
            my $queue    = $queues->[$at];
            my $before   = state_of( $group, $queue, $apart );
            my $got      = $take->( $before, beside($schedule) );
            my $text     = $got ? "$got->{number}: " . text_of( $got->{state} ) : 'none';
            my $expected = started( $group, $queue, $places[$at], $before );
            return "$queue beside $group, apart $apart, kept $schedule: $text, not $expected" if $text ne $expected;
        }
    }
    return;
}

sub first_wrong_end ($ended) {
    my %runs = map { $_->[0] => [ letters( $_->[0] ) ] } $model->{take}->@*;
    for my $group ( sort keys %runs ) {
        my $before = state_of( $group, 'cab', 'B' );
        for my $number ( 0 .. $runs{$group}->@* ) {
            my $run = $runs{$group}[$number];
            for my $result (qw(pass fail timeout overflow)) {
                my ( $action, $apart ) = $run ? $ended{"$run $result"}->@* : ( 'record', q{-} );
                my %after    = ( running => others( $before->{running}, $number ), apart => [ 'B', letters($apart) ] );
                my $expected = "$action: " . text_of( { %$before, %after } );
                my $got      = $ended->( $before, $number, $result );
                my $text     = "$got->{action}: " . text_of( $got->{state} );
                return "$result of run $number in $group: $text, not $expected" if $text ne $expected;
            }
        }
    }
    return;
}

my $anywhere = sub ( $test, $other ) { return 1 };
my $nowhere  = sub ( $test, $other ) { return 0 };
my $nothing  = sub () { return };

sub inventory ( $first, $word ) {
    return [ map { +{ item => $first++, test => $JOB->{$_}{test} } } letters($word) ];
}

sub waiting ($line) {
    my $jobs  = inventory( 0, 'a' . join q{}, letters($line) );
    my $state = state_of( 'a', q{-}, q{-} );
    my $drawn = Test::Mutation::Scheduler::next_job( $state, $nowhere, sub () { return shift @$jobs } );
    return $drawn->{state}->%{qw(drawn line)};
}

sub drained ($state) {
    my @items;
    while ( my $got = Test::Mutation::Scheduler::next_job( { %$state, running => [] }, $anywhere, $nothing ) ) {
        push @items, $got->{item};
        $state = $got->{state};
    }
    return "line (@items)";
}

sub turned ( $next_job, $before, $schedule, $jobs ) {
    my $size = @$jobs;
    my $got  = $next_job->( $before, beside($schedule), sub () { return shift @$jobs } );
    my ( $item, $state ) = $got ? $got->@{qw(item state)} : ( q{-}, $before );
    return "job $item, drawn @{[ $size - @$jobs ]}, " . drained($state);
}

sub first_wrong_turn ($next_job) {
    for my $row ( $model->{turn}->@* ) {
        my ( $group, $schedule, $codes ) = @$row;
        my @codes = $codes =~ /(..)/g;
        for my $line (@$lines) {
            my $length = () = letters($line);
            my $before = { state_of( $group, q{-}, q{-} )->%*, waiting($line) };
            for my $word (@$inventories) {
                my ( $place, $drawn ) = split //, shift @codes;
                my @rest     = grep { $_ ne $place } 1 .. $length + $drawn;
                my $expected = "job $place, drawn $drawn, line (@rest)";
                my $text     = turned( $next_job, $before, $schedule, inventory( $length + 1, $word ) );
                return "line $line, inventory $word beside $group, kept $schedule: $text, not $expected"
                  if $text ne $expected;
            }
        }
    }
    return;
}

subtest 'the table holds every state of its letters' => sub {
    is [ map { scalar @$_ } $queues, $lines, $inventories ], [ 85, 13, 21 ],
      'three tickets wait at most, and two jobs at most wait or remain in the inventory';
    is {
        map { $_ => scalar $model->{$_}->@* } qw(take begun ended turn)
    },
      { take => 43 * 2 * 4, begun => 118, ended => 6 * 4, turn => 4 * 4 },
      'two tests run at most, one test or none stays apart, and the project has four schedules';
    is [ map { length $_->[-1] } $model->{take}->@* ], [ (85) x 344 ], 'each start names a ticket for every queue';
    is [ map { length $_->[-1] } $model->{turn}->@* ], [ ( 2 * 13 * 21 ) x 16 ],
      'each turn names a job for every line and inventory';
};

subtest 'the code starts the ticket of every state of the model' => sub {
    is first_wrong_start( \&Test::Mutation::Scheduler::take ), undef, 'every start agrees';
};

subtest 'the code ends every run as the model' => sub {
    is first_wrong_end( \&Test::Mutation::Scheduler::ended ), undef, 'every end agrees';
};

subtest 'the code gives the turn of every line and inventory of the model' => sub {
    is first_wrong_turn( \&Test::Mutation::Scheduler::next_job ), undef, 'every turn agrees';
};

my ( $take, $ended, $next_job ) = map { Test::Mutation::Scheduler->can($_) } qw(take ended next_job);

sub with_state ( $step, %field ) {
    return { %$step, state => { $step->{state}->%*, %field } };
}

my %WRONG_START = (
    yieldsToRepeat => [
        'ar beside -, apart -, kept -: 0: ' => sub ( $state, $beside ) {
            my @ordinary = grep { !$_->{alone} } $state->{ready}->@*;
            my $got      = $take->( { %$state, ready => \@ordinary }, $beside ) or return $take->( $state, $beside );
            return with_state( $got, ready => others( $state->{ready}, $got->{number} ) );
        }
    ],
    repeatRunsAlone => [
        'r beside a, apart -, kept -: 1: ' => sub ( $state, $beside ) {
            return $take->( $state, $beside ) || $take->( { %$state, running => [] }, $beside );
        }
    ],
    keepsApart => [
        'a beside a, apart A, kept -: 1: ' => sub ( $state, $beside ) {
            my $got = $take->( { %$state, apart => [] }, $beside ) or return;
            return with_state( $got, apart => $state->{apart} );
        }
    ],
    followsProject => [
        'a beside a, apart -, kept AA: 1: ' => sub ( $state, $beside ) {
            return $take->( $state, $anywhere );
        }
    ],
    marksOthers => [
        'a beside a, apart -, kept -: 1: ' => sub ( $state, $beside ) {
            my $got     = $take->( $state, $beside ) or return;
            my $earlier = $state->{running};
            my @running = $got->{state}{running}->@*;
            return with_state( $got, running => [ @$earlier, @running[ @$earlier .. $#running ] ] );
        }
    ],
    marksItself => [
        'a beside a, apart -, kept -: 1: ' => sub ( $state, $beside ) {
            my $got     = $take->( $state, $beside ) or return;
            my @running = $got->{state}{running}->@*;
            $running[-1] = { $running[-1]->%*, overlapped => 0 } if @running > $state->{running}->@*;
            return with_state( $got, running => \@running );
        }
    ],
);

my %WRONG_END = (
    repeatsOverlappedOnly => [
        'fail of run 0 in a: again: ' => sub ( $state, $number, $result ) {
            my @running = map { +{ %$_, overlapped => 1 } } $state->{running}->@*;
            return $ended->( { %$state, running => \@running }, $number, $result );
        }
    ],
    repeatsTimeout => [
        'timeout of run 1 in ao: record: ' => sub ( $state, $number, $result ) {
            return $ended->( $state, $number, $result eq 'timeout' ? 'overflow' : $result );
        }
    ],
    recordsOverflow => [
        'overflow of run 1 in ao: again: ' => sub ( $state, $number, $result ) {
            return $ended->( $state, $number, $result eq 'overflow' ? 'fail' : $result );
        }
    ],
    repeatsOnce => [
        'fail of run 1 in aq: again: ' => sub ( $state, $number, $result ) {
            my $got   = $ended->( $state, $number, $result );
            my $alone = grep { $_->{number} == $number && $_->{alone} } $state->{running}->@*;
            return { %$got, action => $alone && $result ne 'pass' ? 'again' : $got->{action} };
        }
    ],
    findsConflict => [
        'pass of run 1 in aq: record: ' => sub ( $state, $number, $result ) {
            my $got = $ended->( $state, $number, $result );
            return $got if $got->{action} ne 'conflict';
            return { with_state( $got, apart => $state->{apart} )->%*, action => 'record' };
        }
    ],
);

my %WRONG_TURN = (
    prefersIdle => [
        'line -, inventory an beside a, kept -: job 1, drawn 1, ' => sub ( $state, $beside, $draw ) {
            return $next_job->( { %$state, running => [] }, $anywhere, $draw );
        }
    ],
    servesInOrder => [
        'line aa, inventory - beside -, kept -: job 2, drawn 0, ' => sub ( $state, $beside, $draw ) {
            my $got   = $next_job->( $state,        $beside, $draw ) or return;
            my $later = $next_job->( $got->{state}, $beside, $nothing );
            return { %$got, item => $later ? $later->{item} : $got->{item} };
        }
    ],
    drawsBeforeItOverlaps => [
        'line a, inventory n beside a, kept -: job 1, drawn 0, ' => sub ( $state, $beside, $draw ) {
            return $next_job->( $state, $beside, $nothing ) || $next_job->( $state, $beside, $draw );
        }
    ],
);

subtest 'the table refuses each known wrong start' => sub {
    for my $rule ( sort keys %WRONG_START ) {
        my ( $witness, $wrong ) = $WRONG_START{$rule}->@*;
        like first_wrong_start($wrong), qr/\A\Q$witness\E/, "a start without $rule";
    }
};

subtest 'the table refuses each known wrong end' => sub {
    for my $rule ( sort keys %WRONG_END ) {
        my ( $witness, $wrong ) = $WRONG_END{$rule}->@*;
        like first_wrong_end($wrong), qr/\A\Q$witness\E/, "an end without $rule";
    }
};

subtest 'the table refuses each known wrong turn' => sub {
    for my $rule ( sort keys %WRONG_TURN ) {
        my ( $witness, $wrong ) = $WRONG_TURN{$rule}->@*;
        like first_wrong_turn($wrong), qr/\A\Q$witness\E/, "a turn without $rule";
    }
};

subtest 'each rule of the model has a wrong scheduler' => sub {
    is [ sort map { keys %$_ } \%WRONG_START, \%WRONG_END, \%WRONG_TURN ],
      [ sort map { $_->[0] } $model->{alternative}->@* ], 'the tests without a rule name every alternative';
};

done_testing;
