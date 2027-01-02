use v5.36;
use Test2::V0;
use lib 't/contract/lib';
use Samples;
use Test::Mutation::NativePath;
use Test::Mutation::Report::Results;
use Test::Mutation::Selection;

subtest 'the caveats name what limits the conclusions from a result' => sub {
    my $caveats = Test::Mutation::Report::Results->can('caveats');
    ok $caveats, 'the function exists' or return;
    my $result = Samples::result(
        statuses          => ['Survived'],
        warnings          => ['the tests share files'],
        problems          => [ { path => 'lib/B.pm', problem => 'no *.pm file' } ],
        baseline_failures => [ map { { test => $_, output => q{}, errors => q{} } } qw(t/a.t t/b.t) ],
    );
    my ($entry) = $result->entries->@*;
    my @changes =
      map { { change => $_, site => 'a site', before => $entry, after => undef } } qw(unmeasured removed unmeasured);
    is $caveats->( $result, \@changes ),
      [
        'original test failed: t/a.t',
        'original test failed: t/b.t',
        'warning: the tests share files',
        'skipped lib/B.pm: no *.pm file',
        'earlier changes not measured now: 2',
      ],
      'the failing original tests come first, and the number of unmeasured changes last';
    is $caveats->( Samples::result( statuses => ['Survived'] ) ), [], 'a complete measurement has none';
};

sub entry ( $status, %facts ) {
    my ($sample) = Samples::result( statuses => [$status] )->entries->@*;
    return { $sample->%*, reason => undef, detail => undef, by => undef, covered_by => [qw(t/a.t t/b.t)], %facts };
}

sub outcome ( $test, $result, $served = 1 ) {
    return {
        test        => $test,
        result      => $result,
        served      => $served,
        load_failed => 0,
        bypassed    => 0,
        syntax      => undef
    };
}

subtest 'an explanation names the reason, the reaching tests and the results of both attempts' => sub {
    my $explanation = Test::Mutation::Report::Results->can('explanation');
    ok $explanation, 'the function exists' or return;
    my @passed = map { outcome( $_, 'pass' ) } qw(t/a.t t/b.t);
    is $explanation->( entry( 'Survived', observations => [ \@passed, [ $passed[0] ] ] ) ),
      [
        'Reason: every test that loaded the mutant passed',
        'Reached by: t/a.t, t/b.t',
        'First attempt: 2 tests passed',
        'Second attempt: 1 test passed',
      ],
      'a survivor counts the tests that passed';
    my @failed   = ( $passed[0], outcome( 't/b.t', 'fail' ) );
    my %detected = ( detail => 't/b.t failed', by => 't/b.t', observations => [ \@failed ] );
    is $explanation->( entry( 'Killed', %detected ) ),
      [ 'Reached by: t/a.t, t/b.t', 'Killed by: t/b.t', 'First attempt: 1 test passed, t/b.t failed' ],
      'the detecting test is the reason of a detection';
    my @ended = ( outcome( 't/a.t', 'timeout' ), outcome( 't/b.t', 'overflow' ) );
    my %limit = ( reason => 'time-limit', detail => 't/a.t exceeded its time limit', by => 't/a.t' );
    is $explanation->( entry( 'Timeout', %limit, observations => [ \@ended ] ) ),
      [
        'Reason: t/a.t exceeded its time limit',
        'Reached by: t/a.t, t/b.t',
        'Deciding test: t/a.t',
        'First attempt: t/a.t exceeded its time limit, t/b.t exceeded its output limit',
      ],
      'an inconclusive result names each test that a limit ended';
    my @unloaded = ( outcome( 't/a.t', 'pass', 0 ), $passed[1] );
    is $explanation->( entry( 'NoCoverage', reason => 'not-loaded', observations => [ \@unloaded, [] ] ) ),
      [
        'Reason: no test loaded the mutant',
        'Reached by: t/a.t, t/b.t',
        'First attempt: 1 test passed, 1 test passed without loading the mutant',
      ],
      'a test that did not load the mutant counts apart, and an attempt without a test has no line';
    is $explanation->( entry( 'NoCoverage', reason => 'unreached', covered_by => [] ) ),
      [ 'Reason: no test loaded the mutant', 'Reached by: no test' ], 'a change without a test has no attempt';
};

sub selected (%gaps) {
    return Test::Mutation::Selection->new(
        project        => '/project',
        perl           => 'perl',
        catalog_digest => 'none',
        narrowed       => 0,
        inventory      => { mutants => 0, digest => 'none' },
        ( map { $_ => [] } qw(tests mutators mutants rejected unanalyzed) ),
        ( map { $_ => {} } qw(left_out matches digests sources) ),
        %gaps
    );
}

subtest 'a selection names what the analysis made no mutant of' => sub {
    my $omissions = Test::Mutation::Report::Results->can('omissions');
    ok $omissions, 'the function exists' or return;
    is $omissions->( selected() ), [], 'an analysis without a gap';
    my %change  = ( path => 'lib/A.pm', mutator => 'negation', line => 1 );
    my @refused = map { { rule => $_, %change } } qw(same-code declaration);
    is $omissions->( selected( rejected => [ @refused, $refused[0] ] ) ),
      [
        '3 changes not made:',
        '  1  the change removes a declaration that later code names',
        '  2  another change compiles to the same code',
      ],
      'each reason stands once with its number of changes, in the order of the rules';
    my @skipped = { path => 'lib/D.pm', problem => 'the parser finds no document' };
    my %places  = ( 'lib/C.pm' => 2, 'lib/B.pm' => 1 );
    is $omissions->( selected( rejected => [ $refused[1] ], left_out => \%places, unanalyzed => \@skipped ) ),
      [
        '1 change not made:',
        '  1  the change removes a declaration that later code names',
        'warning: lib/B.pm: the analysis left out 1 place, which has no mutant',
        'warning: lib/C.pm: the analysis left out 2 places, which have no mutant',
        'skipped lib/D.pm: the parser finds no document',
      ],
      'the places without a mutant and the skipped files follow by path';
    my @native = ( "lib/caf\xc3\xa9.pm", "lib/\xe6\x97\xa5.pm" );
    my @shown  = map { Test::Mutation::NativePath::text($_) } @native;
    is $omissions->( selected( left_out => { $native[0] => 1, $native[1] => 2 } ) ),
      [
        "warning: $shown[0]: the analysis left out 1 place, which has no mutant",
        "warning: $shown[1]: the analysis left out 2 places, which have no mutant",
      ],
      'a native name shows its letters';
};

done_testing;
