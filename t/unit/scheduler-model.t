use v5.36;
use Test2::V0;
use lib 't/lib';
use ModelTable;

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

done_testing;
