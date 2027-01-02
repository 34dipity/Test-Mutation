use v5.36;
use utf8;
use Test2::V0;
use lib 't/lib', 'xt/lib';
use Gate;
use VerdictCheck;

my @PROVE      = qw(prove -lr t);
my @MAKE       = qw(make test);
my $EVERY_TEST = VerdictCheck::tests_to_ask( { status => 'Survived' } );

sub mutant ( $status, %more ) {
    return { id => "the $status one", status => $status, %more };
}

subtest 'a verdict asks the test that it names or every test' => sub {
    is VerdictCheck::tests_to_ask( mutant( 'Killed', killed_by => 't/a.t' ) ), 't/a.t',
      'a killed mutant asks the test that the run names';
    is [ map { VerdictCheck::tests_to_ask( mutant($_) ) } qw(Survived NoCoverage Ignored Timeout) ],
      [ ($EVERY_TEST) x 4 ], 'every test answers for a mutant that none detected and for one that timed out';
    is [ map { VerdictCheck::tests_to_ask( mutant($_) ) } qw(CompileError NoVerdict Pending) ], [],
      'a mutant that no test ran asks nothing';
    is VerdictCheck::command_for( $EVERY_TEST, \@PROVE ), \@PROVE, 'every test runs by the command of the distribution';
    is VerdictCheck::command_for( 't/a.t',     \@PROVE ), [qw(prove -lr t/a.t)],       'prove takes the name of a test';
    is VerdictCheck::command_for( 't/a.t', \@MAKE ), [qw(make test TEST_FILES=t/a.t)], 'make takes it in a variable';
    like dies { VerdictCheck::command_for( 't/a b.t', \@MAKE ) }, qr{\Aa test command takes no file named t/a b[.]t\n},
      'a name that a shell would split is refused';
};

subtest 'a mutant lands at its line and column' => sub {
    my $source = "package A;\nsub sum { return \$_[0] + \$_[1] }\n1;\n";
    my %plus   = ( line => 2, column => 24, original => q{+},           replacement => q{-} );
    my %header = ( line => 1, column => 1,  original => "package A;\n", replacement => q{} );
    is VerdictCheck::bytes_with_mutant( $source, \%plus ), $source =~ s/[+]/-/r,
      'the replacement stands in the place of the original';
    is VerdictCheck::bytes_with_mutant( $source, \%header ), $source =~ s/\A.*\n//r,
      'an original may end with its line';
    is VerdictCheck::bytes_with_mutant( $source, { %plus, column => 23 } ), undef, 'another column holds other code';
    is VerdictCheck::bytes_with_mutant( $source, { %plus, line   => 9 } ),  undef, 'a line past the end holds no code';

    my $latin = "my \$\xE9 = '\xFC' . 1;\n";
    my %dot   = ( line => 1, column => 13, original => q{.}, replacement => q{x} );
    is VerdictCheck::bytes_with_mutant( $latin, \%dot ), $latin =~ s/[.]/x/r, 'a column counts bytes outside UTF-8';
    utf8::encode( my $utf8 = $latin );
    is VerdictCheck::bytes_with_mutant( $utf8, \%dot ), $utf8 =~ s/[.]/x/r, 'and it counts characters in UTF-8';
};

my %PASS   = ( exit => 0,  limit => 0, files => 2 );
my %FAIL   = ( exit => 1,  limit => 0, files => 2 );
my %HANG   = ( exit => 15, limit => 1, files => undef );
my %NO_RUN = ( exit => 2,  limit => 0, files => undef );

sub disputed ( $mutant, $answer, $control = \%PASS ) {
    my %verdicts = ( controls => {}, answers => {} );
    $verdicts{controls}{ VerdictCheck::tests_to_ask($mutant) } = $control;
    $verdicts{answers}{ $mutant->{id} } = $answer;
    return [ map { $_->{kind} } VerdictCheck::disputes( [$mutant], \%verdicts )->@* ];
}

subtest 'the tests confirm a verdict that is right' => sub {
    my $killed = mutant( 'Killed', killed_by => 't/a.t' );
    is disputed( $killed,    \%FAIL ),                   [], 'the killing test fails with a killed mutant';
    is disputed( $killed,    { %HANG, reported => 1 } ), [], 'or it reports a failure and then runs past the limit';
    is disputed( mutant($_), \%PASS ), [], "every test passes with a mutant that is $_"
      for qw(Survived NoCoverage Ignored);
    is disputed( mutant('Timeout'), \%HANG ), [], 'a test runs on with a mutant that timed out';
    is disputed( mutant('Timeout'), \%FAIL ), [], 'or it fails where the longer limit lets it end';
    is VerdictCheck::disputes( [ map { mutant($_) } qw(CompileError NoVerdict Pending) ], {} ), [],
      'a mutant that no test ran needs no answer';
};

subtest 'the check rejects each answer that contradicts its verdict' => sub {
    my $killed    = mutant( 'Killed', killed_by => 't/a.t' );
    my $survived  = mutant('Survived');
    my $no_answer = 'the tests give no answer about a mutant';
    my $missed    = 'a test fails with a mutant that no test detected';
    my @cases     = (
        [ $killed,              \%PASS,             'the test that killed a mutant passes with it' ],
        [ $survived,            \%FAIL,             $missed ],
        [ mutant('NoCoverage'), \%FAIL,             $missed ],
        [ mutant('Ignored'),    \%FAIL,             $missed ],
        [ mutant('Timeout'),    \%PASS,             'every test passes with a mutant that timed out' ],
        [ $killed,              { misplaced => 1 }, 'the file holds other code at the place of a mutant' ],
        [ $killed,   \%HANG,                   $no_answer, 'the killing test runs past the limit' ],
        [ $killed,   \%NO_RUN,                 $no_answer, 'the harness ends without a summary' ],
        [ $killed,   undef,                    $no_answer, 'the record lacks the mutant' ],
        [ $survived, \%HANG,                   $no_answer, 'a test runs past the limit' ],
        [ $survived, { %HANG, reported => 1 }, $missed,    'a test reports a failure and then runs past the limit' ],
        [ $survived, { %PASS, files => 0 },    $no_answer, 'no test ran' ],
        [ $survived, { %PASS, files => 1 },    $no_answer, 'fewer test files ran than without the mutant' ],
    );
    my %rejected;
    for my $case (@cases) {
        my ( $mutant, $answer, $kind, $why ) = $case->@*;
        is disputed( $mutant, $answer ), [$kind], "$mutant->{status}: " . ( $why || $kind );
        $rejected{$kind} = 1;
    }
    my $unsound = 'a test that answers for a mutant fails without it';
    for my $control ( \%FAIL, \%HANG, \%NO_RUN, { %PASS, files => 0 } ) {
        $rejected{$_} = 1 for disputed( $killed, \%FAIL, $control )->@*;
        is disputed( $killed, \%FAIL, $control ), [$unsound], 'a test that fails without a mutant answers nothing';
    }
    is [ map { $_->{kind} } VerdictCheck::disputes( [$killed], {} )->@* ], [$no_answer], 'a record without answers';
    is [ sort keys %rejected ], [ sort( VerdictCheck::kinds() ) ], 'each kind of contradiction has a rejected answer';
    Gate::checked( 'kinds of contradiction with a rejected answer', scalar keys %rejected, at_least => 6 );
};

done_testing;
