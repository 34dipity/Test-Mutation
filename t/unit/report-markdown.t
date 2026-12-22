use v5.36;
use Test2::V0;
use lib 't/contract/lib';
use Samples;
use Test::Mutation::Report::GitHub;

subtest 'a cell shows its text as written and stays one cell' => sub {
    my $loaded = eval { require Test::Mutation::Report::Markdown };
    ok $loaded, 'the library renders Markdown in one place' or return;
    is( Test::Mutation::Report::GitHub->can('_cell'), undef, 'the job summary escapes no text of its own' );
    is Test::Mutation::Report::Markdown::escaped("a|b\r\nc"), 'a&#124;b&#13;&#10;c',
      'a pipe and a line break end no cell';
    is Test::Mutation::Report::Markdown::escaped('*a* _b_ `c` [d](e) <f> &g; \h'),
      '&#42;a&#42; &#95;b&#95; &#96;c&#96; &#91;d&#93;(e) &#60;f&#62; &#38;g; &#92;h',
      'no character of the text starts markup';
    is Test::Mutation::Report::Markdown::row( [ 'lib/A.pm', 'replaced | with &', '1' ] ),
      '| lib/A.pm | replaced &#124; with &#38; | 1 |', 'a row holds one cell for each text';
};

subtest 'the overview states the scope, the decision, the score, and the count of every status' => sub {
    my $overview = Test::Mutation::Report::Markdown->can('overview');
    ok $overview, 'the module renders the overview of a result' or return;
    my $result = Samples::result( statuses => [qw(Killed Survived Timeout)], selection => { since => 'a_b' } );
    is $overview->( $result, 75 ), <<'MARKDOWN', 'the overview of a gated run';
## Mutation testing

Scope: changes since a&#95;b
Undetected: 1
Result: measured
Gate: failed (minimum 75%)

Score: **50.0%** (1 of 2 valid mutants)

| Killed | Survived | No coverage | Timeout | Compile error | No verdict | Ignored | Pending |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 1 | 0 | 1 | 0 | 0 | 0 | 0 |
MARKDOWN
    is index( Test::Mutation::Report::GitHub::summary( $result, 75 ), $overview->( $result, 75 ) ), 0,
      'the job summary opens with the same text';
    is Test::Mutation::Report::Markdown::score( Samples::result( statuses => ['Killed'] ) ),
      'Score: **100.0%** (1 of 1 valid mutant)', 'one valid mutant';
    is Test::Mutation::Report::Markdown::score( Samples::result( statuses => ['Timeout'] ) ), 'Score: none',
      'no score without a valid mutant';
};

subtest 'the report lists every change that needs attention' => sub {
    my $render = Test::Mutation::Report::Markdown->can('render');
    ok $render, 'the module renders a whole result' or return;
    my $result = Samples::result(
        statuses  => [qw(Survived Killed Ignored Survived NoCoverage Timeout CompileError NoVerdict Pending)],
        min_score => 20,
    );
    my $columns = "| ID | Location | Mutator | Change |\n| --- | --- | --- | --- |\n";
    my $listed  = sub ( $heading, @numbers ) {
        my @rows = map { "| 00000000000$_ | lib/Sample.pm:$_:23 | arithmetic | replaced + with - |\n" } @numbers;
        return join q{}, "\n### $heading\n\n", $columns, @rows;
    };
    is $render->($result),
      join( q{},
        Test::Mutation::Report::Markdown::overview( $result, 20 ),
        $listed->( 'Survived',       1, 4 ),
        $listed->( 'No coverage',    5 ),
        $listed->( 'Timeout',        6 ),
        $listed->( 'Compile errors', 7 ),
        $listed->( 'No verdict',     8 ),
        <<'MARKDOWN' ), 'each section lists its changes in the order of the result';

### Files

| File | Score | Killed | Survived | No coverage | Other |
| --- | --- | --- | --- | --- | --- |
| lib/Sample.pm | 25.0% | 1 | 2 | 1 | 1 timeout, 1 compile error, 1 no verdict, 1 ignored, 1 pending |

Next: mutation show 000000000001
MARKDOWN
};

subtest 'the report names what weakens the measurement' => sub {
    my $result = Samples::result(
        sources           => {},
        baseline_failures => [ map { { test => "t/a_$_.t", output => "not ok 1\n", errors => q{} } } 1, 2 ],
        warnings          => ['the tests share <files>'],
        problems          => [ { path => 'lib/B.pm', problem => 'no *.pm file' } ],
    );
    like Test::Mutation::Report::Markdown::render($result), qr/\n\n\Q$_\E\z/, 'the notes stand before the next step'
      for <<'MARKDOWN';
### Notes

- original test failed: t/a&#95;1.t
- original test failed: t/a&#95;2.t
- warning: the tests share &#60;files&#62;
- skipped lib/B.pm: no &#42;.pm file

Next: mutation baseline
MARKDOWN
};

subtest 'a comparison lists what became of each change' => sub {
    my $result = Samples::result( statuses => [qw(Killed Survived Timeout Ignored NoCoverage)] );
    my ( $killed, $survived, $timeout, $ignored, $uncovered ) = $result->entries->@*;
    my @pairs = (
        [ remaining  => $uncovered, $survived ],
        [ unmeasured => $survived,  undef ],
        [ new        => undef,      $uncovered ],
        [ undecided  => $survived,  $timeout ],
        [ detected   => $survived,  $killed ],
        [ suppressed => $survived,  $ignored ],
        [ removed    => $survived,  undef ],
        [ new        => $killed,    $survived ],
        [ unmeasured => $uncovered, undef ],
    );
    my @changes = map { { change => $_->[0], site => 'a site', before => $_->[1], after => $_->[2] } } @pairs;
    my $columns = "| ID | Location | Mutator | Change | Before | Now |\n| --- | --- | --- | --- | --- | --- |\n";
    my $cells   = "| 00000000000%d | lib/Sample.pm:%d:23 | arithmetic | replaced + with - | %s |\n";
    my $listed  = sub ( $heading, @rows ) {
        return join q{}, "\n### $heading\n\n", $columns, map { sprintf $cells, $_->[0], $_->@* } @rows;
    };
    my $text = eval { Test::Mutation::Report::Markdown::render( $result, \@changes ) };
    ok defined $text, 'the report takes the changes of a comparison' or return;
    my ( $before_files, $behind_files ) = split /\n### Files\n/, $text;
    is $before_files,
      join( q{},
        Test::Mutation::Report::Markdown::overview( $result, undef ),
        $listed->( 'New undetected changes',        [ 5, '- | NoCoverage' ], [ 2, 'Killed | Survived' ] ),
        $listed->( 'Changes without a verdict now', [ 3, 'Survived | Timeout' ] ),
        $listed->( 'Changes that tests detect now', [ 1, 'Survived | Killed' ] ),
        $listed->( 'Changes suppressed now',        [ 4, 'Survived | Ignored' ] ),
        $listed->( 'Changes no longer present',     [ 2, 'Survived | -' ] ),
        $listed->( 'Remaining undetected changes',  [ 2, 'NoCoverage | Survived' ] ) ),
      'each change stands under its kind with both statuses';
    like $behind_files, qr/\n- earlier changes not measured now: 2\n\nNext: mutation show 000000000005\n\z/,
      'the notes count the changes without a later measurement, and the first new change is next';
    my $equal = Test::Mutation::Report::Markdown::render( $result, [] );
    like $equal,   qr/\nNext: mutation show 000000000002\n\z/, 'without a new change the result gives the next step';
    unlike $equal, qr/### (?!Files)/,                          'equal reports have no section of changes and no notes';
};

done_testing;
