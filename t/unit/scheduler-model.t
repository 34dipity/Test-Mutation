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

sub task_text ($task) {
    return join q{ }, map { "$_=" . ( $task->{$_} // q{-} ) } sort keys %$task;
}

sub text_of ($state) {
    my ( $ready, $running ) = map {
        join q{, }, map { task_text($_) } $state->{$_}->@*
    } qw(ready running);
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
    my $take = Test::Mutation::Scheduler->can('take');
    ok $take, 'the scheduler starts a ticket' or return;
    is first_wrong_start($take), undef, 'every start agrees';
};

subtest 'the table refuses each known wrong start' => sub {
    like first_wrong_start( sub ( $state, $beside ) { return } ), qr/\Ac beside -, apart -, kept -: none, not 0: /,
      'a scheduler that starts no ticket';
};

done_testing;
