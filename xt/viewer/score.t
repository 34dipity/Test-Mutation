use v5.36;
use Test2::V0;
use lib 't/contract/lib', 't/e2e/lib', 't/lib';
use Encode     ();
use File::Temp ();
use Gate;
use Samples;
use Space;
use Test::Mutation::Report::Json;

# The HTML report bundles a viewer that computes its own score from the statuses of the report file.
my $bundle    = 'lib/Test/Mutation/Report/resources/mutation-test-elements.js';
my $directory = File::Temp::tempdir( CLEANUP => 1 );
my $failure   = [ { test => 't/sample.t', output => "not ok 1\n", errors => q{} } ];
my ( @cases, @files );
for my $shape ( Space::shapes()->@* ) {
    my @sets = map { ( [ $_->@*, undef ], [ $_->@*, 'INT' ] ) } Space::result_sets()->@*;
    for my $sample ( @sets, [ 'failing', [], undef ] ) {
        my ( $label, $names, $signal ) = $sample->@*;
        my $result = Samples::result(
            statuses    => $names,
            interrupted => $signal,
            letters     => $shape->{letters},
            lines       => $shape->{lines},
            ( $label eq 'failing' ? ( baseline_failures => $failure ) : () ),
        );
        my $path = "$directory/" . @files . '.json';
        open my $handle, '>:raw', $path or die "create $path: $!";
        print {$handle}
          Encode::encode( 'UTF-8', Test::Mutation::Report::Json::render( $result, high => 80, low => 60 ) )
          or die "write $path: $!";
        close $handle or die "close $path: $!";
        push @files, $path;
        push @cases, [ "$shape->{label} $label", $result->tally->{score} ];
    }
}

open my $viewer, '-|', 'node', 'xt/viewer/score.cjs', $bundle, @files or die "run node: $!";
chomp( my @scores = readline $viewer );
close $viewer or die "the viewer script failed with status $?\n";

# A score without a valid mutant is NaN in the viewer and undefined in the report, and both read as none.
sub differences ( $cases, $scores ) {
    my @different;
    for my $index ( keys $cases->@* ) {
        my ( $label, $ours ) = $cases->[$index]->@*;
        my $theirs = $scores->[$index] eq 'NaN' ? 'none' : sprintf '%.6f', $scores->[$index];
        $ours = defined $ours ? sprintf '%.6f', $ours : 'none';
        push @different, "$label: the viewer gives $theirs and the report $ours" if $theirs ne $ours;
    }
    return \@different;
}

subtest 'the comparison rejects a viewer score that differs from the report' => sub {
    is differences( [ [ 'equal', 0.5 ], [ 'empty', undef ] ], [ '0.5', 'NaN' ] ), [],
      'an equal score and two missing scores';
    is differences( [ [ 'lower', 0.5 ], [ 'missing', undef ], [ 'invented', 1 ] ], [ '0.25', '0', 'NaN' ] ),
      [
        'lower: the viewer gives 0.250000 and the report 0.500000',
        'missing: the viewer gives 0.000000 and the report none',
        'invented: the viewer gives none and the report 1.000000',
      ],
      'a different score and a score on one side alone';
};

is scalar @scores, scalar @cases, 'the viewer scores every report';
is differences( \@cases, \@scores ), [],
  'the viewer gives the score of the report for every report of the contract space';
my $undefined = grep { !defined $_->[1] } @cases;
ok $undefined && $undefined < @cases, "$undefined reports without a valid mutant have no score in either";
Gate::checked( 'reports that the viewer scored', scalar @scores, at_least => 200 );

done_testing;
