use v5.36;
use Test2::V0;
use lib 't/shim/lib';
use ConditionTwins;
use Test::Mutation::Mutant::Generator;
use Test::Mutation::Mutator::Catalog;
use Test::Mutation::Source;
use Test::Mutation::Syntax::PPI;

# The generator skips the negation of a whole condition when the swapped keyword compiles to the same code.
# t/shim/compiled-code.t checks the same cases with the deparser of each supported Perl.

my @NEGATING = qw(negation predicate match);

sub generated ( $code, %select ) {
    my $source = Test::Mutation::Source->new( path => 'lib/X.pm', text => $code, encoding => 'UTF-8' );
    my $perl   = delete $select{perl};
    my $mutators =
      Test::Mutation::Mutator::Catalog::choose( profile => 'default', enable => [], disable => [], %select );
    return Test::Mutation::Mutant::Generator::generate(
        source   => $source,
        analysis => Test::Mutation::Syntax::PPI::analyze($source),
        mutators => $mutators,
        defined $perl ? ( perl => $perl ) : (),
    );
}

sub applied ( $code, $mutant ) {
    my $text = $code;
    substr $text, $mutant->start, $mutant->end - $mutant->start, $mutant->replacement;
    return $text;
}

# The mutants of the named mutators that turn the code into the given text.
sub making ( $generated, $code, $text, @names ) {
    my %named = map { $_ => 1 } @names;
    return [ grep { $named{ $_->mutator } && applied( $code, $_ ) eq $text } $generated->{mutants}->@* ];
}

sub same_code ($generated) {
    return [ map { [ $_->@{qw(mutator line)} ] } grep { $_->{rule} eq 'same-code' } $generated->{rejected}->@* ];
}

for my $case ( ConditionTwins::cases() ) {
    my ( $name, $code ) = $case->@{qw(name original)};
    subtest $name => sub {
        my $alone = generated( $code, disable => ['condition-negation'] );
        my ($twin) = making( $alone, $code, $case->{negated}, @NEGATING )->@*;
        ok $twin, 'a negating mutator writes the negated condition';
        is same_code($alone), [], 'and without the swap the generator keeps it';

        my $all = generated($code);
        is scalar making( $all, $code, $case->{swapped}, 'condition-negation' )->@*, 1, 'the swap stays';
        my $kept = making( $all, $code, $case->{negated}, @NEGATING );
        if ( $case->{expect} eq 'skip' ) {
            is $kept,           [],                                       'the negation is left out';
            is same_code($all), [ [ $twin->mutator, $twin->from->[0] ] ], 'as a change with the code of the swap';
        }
        else {
            is scalar @$kept,   1,  'the negation stays';
            is same_code($all), [], 'and no change is left out';
        }
    };
}

subtest 'a suppressed mutant keeps its twin' => sub {
    for my $directive ( 'condition-negation', 'negation' ) {
        my $code =
          "sub f {\n    my (\$x) = \@_;\n    g() if !\$x;    ## no mutate ($directive)\n    return 2;\n}\n1;\n";
        my $generated = generated($code);
        is same_code($generated), [], "a comment that suppresses $directive keeps both mutants";
        is scalar making( $generated, $code, $code =~ s/ if !/ if /r, 'negation' )->@*, 1, 'the negation stays';
    }
};

subtest 'a suppressed pair leaves the pairs around it to the rule' => sub {
    my $code = join "\n", 'sub f {', '    my ( $x, $y, $z ) = @_;', '    g() if !$x;',
      '    g() if !$y;    ## no mutate (negation)', '    g() if !$z;', '    return 2;', '}', '1;', q{};
    is same_code( generated($code) ), [ [ 'negation', 3 ], [ 'negation', 5 ] ],
      'the negations before and after the comment are left out';
};

subtest 'a condition of two statements keeps both mutants' => sub {
    my $code      = "sub f {\n    my ( \$x, \$y ) = \@_;\n    if ( !\$x; \$y ) { g() }\n    return 2;\n}\n1;\n";
    my $generated = generated($code);
    is same_code($generated),                                               [], 'no change is left out';
    is scalar making( $generated, $code, $code =~ s/!//r, 'negation' )->@*, 1,  'the negation stays';
};

# The text of each token that the analysis marks as the negation of a whole condition.
sub marked ($code) {
    my $source = Test::Mutation::Source->new( path => 'lib/X.pm', text => $code, encoding => 'UTF-8' );
    my @spans  = map { $_->facts->{twin} || () } Test::Mutation::Syntax::PPI::analyze($source)->{sites}->@*;
    return [ map { substr $code, $_->[0], $_->[1] - $_->[0] } @spans ];
}

subtest 'the analysis marks a test that negates the condition, and no other operator before it' => sub {
    my %marked = (
        'g() if !$x;'        => [q{!}],
        'g() if -e $x;'      => ['-e'],
        'g() if defined $x;' => ['defined'],
        'g() if $x =~ /a/;'  => ['=~'],
        'g() if -$x;'        => [],
        'g() if \\$x;'       => [],
        'g() if ~$x;'        => [],
        'g() if ref $x;'     => [],
        'g() if $x == 1;'    => [],
    );
    for my $body ( sort keys %marked ) {
        is marked("sub f {\n    my (\$x) = \@_;\n    $body\n    return 2;\n}\n1;\n"), $marked{$body}, $body;
    }
};

subtest 'tests on a Perl that keeps the negation keep both mutants' => sub {
    is $Test::Mutation::Mutant::Generator::NEGATION_FOLDED_FROM, $ConditionTwins::FOLDED_FROM,
      'the generator names the release from which t/shim/compiled-code.t checks the folding';
    my $code = "sub f {\n    my (\$x) = \@_;\n    g() if !\$x;\n    return 2;\n}\n1;\n";
    is same_code( generated( $code, perl => 5.024 ) ), [], 'Perl 5.24 keeps the negation';
    is same_code( generated( $code, perl => 5.026 ) ), [ [ 'negation', 3 ] ], 'Perl 5.26 leaves it out';
    is same_code( generated( $code, perl => 5.036 ) ), [ [ 'negation', 3 ] ], 'and so does Perl 5.36';
};

subtest 'a run without the swap keeps the negation' => sub {
    my $code = "sub f {\n    my (\$x) = \@_;\n    g() if !\$x;\n    return 2;\n}\n1;\n";
    for my $disabled (qw(condition-negation negation)) {
        is same_code( generated( $code, disable => [$disabled] ) ), [], "without $disabled";
    }
};

done_testing;
