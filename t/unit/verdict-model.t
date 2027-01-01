use v5.36;
use Test2::V0;
use List::Util qw(mesh);
use Test::Mutation::Verdict;

my @FIELDS = qw(status served tests by reason waiting timeouts);

sub rows ($path) {
    open my $file, '<', $path or die "read $path: $!";
    my %rows;
    while ( defined( my $line = readline $file ) ) {
        chomp $line;
        my ( $kind, @cells ) = split /\t/, $line;
        push $rows{$kind}->@*, \@cells;
    }
    close $file or die "close $path: $!";
    return \%rows;
}

sub product (@columns) {
    my @tuples = ( [] );
    for my $values (@columns) {
        my @longer;
        for my $tuple (@tuples) {
            push @longer, map { [ @$tuple, $_ ] } @$values;
        }
        @tuples = @longer;
    }
    return @tuples;
}

sub combinations ($columns) {
    my @names = map { $_->[0] } @$columns;
    return map { +{ mesh \@names, $_ } } product( map { [ split /,/, $_->[1] ] } @$columns );
}

sub defined_fields ($text) {
    return map { $_ => $text->{$_} eq q{-} ? undef : $text->{$_} } keys %$text;
}

sub observation ($text) {
    my %field = defined_fields($text);
    $field{anomaly} &&= { reason => $field{anomaly}, detail => 'an anomaly' };
    delete $field{read_check} if !defined $field{read_check};
    return { test => 'current', %field };
}

sub fields ($text) {
    return $text eq q{-} ? () : map { split /=/ } split q{ }, $text;
}

sub state_of ($text) {
    my %field = defined_fields($text);
    if ( defined $field{waiting} ) {
        my ( $status, $reason, $by ) = split /:/, $field{waiting};
        $field{waiting} = { status => $status, reason => $reason, by => $by, detail => 'an earlier test' };
    }
    return { %field, detail => undef };
}

sub text_of ($state) {
    my %field = ( %$state, served => $state->{served} ? 1 : 0 );
    $field{waiting} = join q{:}, $field{waiting}->@{qw(status reason by)} if $field{waiting};
    return join q{ }, map { $_ . q{=} . ( $field{$_} // q{-} ) } @FIELDS;
}

sub after ( $before, $change ) {
    my %field = ( %$before, fields($change) );
    return join q{ }, map { "$_=$field{$_}" } @FIELDS;
}

my $model        = rows('t/unit/fixtures/verdict-model.txt');
my @observations = map { observation($_) } combinations( $model->{column} );
my @effects      = map { split //, $_->[1] } $model->{effects}->@*;
my @states       = map { +{ fields( $_->[1] ) } } $model->{state}->@*;

sub expected_steps () {
    my %after;
    for my $row ( $model->{step}->@* ) {
        my ( $number, $effect, $change ) = @$row;
        $after{$number}{$effect} = $change eq 'refused' ? $change : after( $states[$number], $change );
    }
    return \%after;
}

sub first_wrong_step ($step) {
    local $SIG{__WARN__} = sub ($warning) { die $warning };
    my $after = expected_steps();
    my %first;
    $first{ $effects[$_] } //= $_ for keys @effects;
    for my $order ( [ sort { $a <=> $b } values %first ], [ keys @observations ] ) {
        for my $number ( sort { $a <=> $b } keys %$after ) {
            my $state = state_of( $states[$number] );
            for my $index (@$order) {
                my $text     = eval { text_of( $step->( $state, $observations[$index] ) ) };
                my $got      = defined $text ? $text : 'refused';
                my $expected = $after->{$number}{ $effects[$index] };
                return "state $number, effect $effects[$index]: $got, not $expected" if $got ne $expected;
            }
        }
    }
    return;
}

subtest 'the code gives the state of every step of the model' => sub {
    is scalar @observations,                                5760,  'the columns give every observation';
    is scalar @effects,                                     5760,  'the table holds the effect of each one';
    is first_wrong_step( \&Test::Mutation::Verdict::step ), undef, 'every state and observation agree';
};

done_testing;
