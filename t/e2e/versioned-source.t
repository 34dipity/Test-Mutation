use v5.36;
use Test2::V0;
use Cwd        ();
use File::Temp ();
use lib 't/e2e/lib';
use Fixture qw(copy_of run_fixture statuses write_file);
use Test::Mutation::Merge;
use Test::Mutation::Source;

# A version line runs while the file loads, and it names no read, so it leaves every compiler input known.
my $VERSION_LINE = "our \$VERSION = '0.01';\n";

# A copy of a fixture project whose module sets a version below its last sub, so the line moves no mutant.
sub versioned ( $fixture, $module ) {
    my $root   = copy_of($fixture);
    my $source = Test::Mutation::Source::read_bytes("$root/$module");
    is $source =~ s/^1;$/${VERSION_LINE}1;/mg, 1, "$module sets one version";
    write_file( "$root/$module", $source );
    return $root;
}

sub directory () {
    return Cwd::abs_path( File::Temp::tempdir( CLEANUP => 1 ) );
}

subtest 'a second run reuses every verdict of a module with a version line' => sub {
    my $root    = versioned( 'calc', 'lib/Calc.pm' );
    my ($first) = run_fixture( $root, cache => 1 );
    my ($again) = run_fixture( $root, cache => 1 );
    is $first->unknown_compiler_inputs, undef,            'the run names the compiler inputs of the module';
    is $first->warnings,                [],               'and prints no warning about them';
    is $again->reused,                  21,               'the second run reuses each verdict of the first one';
    is statuses($again),                statuses($first), 'and gives the same verdicts';
};

subtest 'the shards of a module with a version line merge into one result' => sub {
    my $root = versioned( 'calc', 'lib/Calc.pm' );
    my @parts;
    for my $part ( 1, 2 ) {
        my ($result) = run_fixture( $root, cache => 0, shard => "$part/2" );
        push @parts, { name => "part $part", result => $result };
    }
    my ($whole) = run_fixture( $root, cache => 0 );
    is statuses( Test::Mutation::Merge::merge( \@parts ) ), statuses($whole), 'the merge gives the verdicts of one run';
};

subtest 'a mutant with the same code leaves the score of a module with a version line' => sub {
    my ($result) = run_fixture( versioned( 'equivalent', 'lib/Fold.pm' ) );
    is [ sort map { $_->{reason} } grep { $_->{status} eq 'Ignored' } $result->entries->@* ],
      [qw(same-code-as-mutant same-code-as-original)], 'the run compares the code of both mutants';
    is $result->tally->{score}, 6 / 8 * 100, 'and the score counts the other mutants alone';
};

subtest 'a run after a change tries each recorded detector of a module with a version line' => sub {
    my $root   = directory();
    my $module = "package Number;\nsub next_number { return \$_[0] + 1 }\n${VERSION_LINE}1;\n";
    my $call   = "use Test::More tests => 1;\nuse Number;\nmy \$number = Number::next_number(2);\n";
    write_file( "$root/lib/Number.pm", $module );
    write_file( "$root/t/a.t",         $call . "pass 'the call completed';\n" );
    write_file( "$root/t/z.t",         $call . "is \$number, 3, 'the next number';\n" );
    my ($first) = run_fixture( $root, cache => 1, jobs => 1 );
    is [ map { $_->{by} } $first->entries->@* ], [ ('t/z.t') x 3 ], 'the last test detects each mutant';
    write_file( "$root/lib/Number.pm", $module . "# changed\n" );
    my ($tried) = run_fixture( $root, cache => 1, jobs => 1 );
    is [ $tried->reused, $tried->stats->@{qw(trials trial_kills tests_ahead)} ], [ 0, 3, 3, 3 ],
      'the recorded test runs alone on each mutant of the changed module';
};

subtest 'a library module with a version line stays a compiler input of the module that loads it' => sub {
    my $area = directory();
    my $root = "$area/project";
    local $ENV{TEST_PROJECT_LIBRARY} = "$area/library";
    my $library = "package Defaults;\n${VERSION_LINE}sub count () { 3 }\n1;\n";
    write_file( "$area/library/Defaults.pm", $library );
    write_file( "$root/t/pass.t",            "use Test::More tests => 1;\npass 'ready';\n" );
    write_file( "$root/lib/Idle.pm",         <<'PERL' );
package Idle;
use lib $ENV{TEST_PROJECT_LIBRARY};
use Defaults;
sub small { return $_[0] < Defaults::count() }
1;
PERL
    my ($cold) = run_fixture( $root, cache => 1 );
    my ($warm) = run_fixture( $root, cache => 1 );
    is $cold->unknown_compiler_inputs, undef, 'the run names the library module among the compiler inputs';
    is $warm->reused,                  scalar $cold->entries->@*, 'the unchanged library permits reuse';
    write_file( "$area/library/Defaults.pm", $library =~ s/3/7/r );
    my ($changed) = run_fixture( $root, cache => 1 );
    is $changed->reused, 0, 'a change of the library module asks for a new measurement';
};

done_testing;
