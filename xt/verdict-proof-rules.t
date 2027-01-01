use v5.36;
use Test2::V0;
use Cwd        ();
use File::Copy ();
use lib 't/lib', 't/e2e/lib', 'xt/lib';
use BoundedCommandCapture qw(capture_command);
use Fixture               qw(write_file);
use Gate;
use PhysicalPath;
use ProofRules;
use Test::Mutation::Source;
use Test::Mutation::Tap ();

my @SOURCES = qw(Verdict Tap Pool Runner Score);
my @FLAGS   = (
    qw(decidedGuard conflictWaits limitBeforeLoad servedAfterLoad loadFailureFirst timeoutKeepsWaiting),
    qw(waitsBelowBudget survivedNeedsLoad),
);
my @STATEMENTS = (
    qw(stopFirst trialNeedsKilled dedupUndetectedOnly stepChecksInOrder concludeKeepsTheRest timeoutResultIsRead),
    qw(tapFailureIsKept poolEndingIsRead detectorRestartsTheJob inventoryIsRead),
);

my $LEAN = <<'SH';
#!/bin/sh
case "$1" in
--run) printf '%s' "$PRINTED_TABLE" && exit "$LEAN_STATUS" ;;
esac
SH

my $DOCKER = <<'SH';
#!/bin/sh
set -eu
case "$1" in
version) echo arm64 ;;
build) echo sha256:image ;;
run)
    until [ "$1" = timeout ]; do
        case "$1" in
        type=bind,source=*) inputs=${1#type=bind,source=} ;;
        esac
        shift
    done
    ls "${inputs%%,*}" >"$HANDED_OVER"
    shift 3
    echo "$@"
    ;;
esac
SH

sub source_text ($path) {
    return Test::Mutation::Source::read_bytes($path);
}

sub stubbed_run ( $program, $stub, $directory, $command, %environment ) {
    my $tools = PhysicalPath::temporary();
    chmod oct '755', write_file( "$tools/$program", $stub ) or die "make the stub of $program executable: $!";
    return capture_command(
        command      => $command,
        cwd          => $directory,
        environment  => { %ENV, PATH => "$tools:$ENV{PATH}", %environment },
        output_limit => 65_536,
        timeout      => 60,
    );
}

sub checker_run ( $held, $printed, $status, @arguments ) {
    my $inputs = PhysicalPath::temporary();
    for my $source ( qw(check.pl VerdictCore.lean VerdictTable.lean), '../lib/ProofCounterexampleGate.pm' ) {
        File::Copy::copy( "xt/proofs/$source", $inputs ) or die "copy $source: $!";
    }
    write_file( "$inputs/verdict-model.txt", $held );
    return stubbed_run(
        lean => $LEAN,
        $inputs, [ $^X, 'check.pl', @arguments ],
        TMPDIR        => PhysicalPath::temporary(),
        PRINTED_TABLE => $printed,
        LEAN_STATUS   => $status,
    );
}

subtest 'the verdict rules that let a run skip tests come from the source' => sub {
    my $rules = ProofRules::verdict_lean( map { source_text("lib/Test/Mutation/$_.pm") } @SOURCES );
    like $rules, qr/^  \Q$_\E := true\n/m,          "$_ is bound to the production source" for @FLAGS;
    like $rules, qr/^def \Q$_\E : Bool := true\n/m, "$_ is bound to the production source" for @STATEMENTS;
    like $rules, qr/^  timeoutsTried := 2\n/m,      'the proof input keeps the budget of timeouts';
    like $rules, qr/^  timeoutStep := 1\n/m,        'the proof input counts each timeout once';
    like $rules, qr/^  heldBytes := \Q${\ Test::Mutation::Tap::held_bytes() }\E\n/m,
      'the proof input keeps the bound of the TAP reader';
    like $rules, qr/^    \| \.plan => \[\.planned, \.planned, \.failed, \.closed, \.failed, \.failed\]\n/m,
      'the proof input keeps the phases after a plan line';
};

subtest 'the proof gate checks the verdict model and its theorems' => sub {
    my $bound    = source_text('xt/proofs/Verdict.lean');
    my @theorems = (
        qw(stopAtFirstDecision neutralObservationsDecideNothing skippingATestThatNeverLoads timeoutBudget),
        qw(skippingATestThatNeverReaches scoreIgnoresTheRepresentative detectorKeepsUndetected),
        qw(productionVerdictRulesAreSourceBound),
    );
    like $bound, qr/^theorem \Q$_\E\b/m,                             "$_ is a theorem of the bound model" for @theorems;
    unlike source_text('xt/proofs/VerdictCore.lean'), qr/^import /m, 'the generic model imports no generated rule';

    my $runner = source_text('xt/bin/check-measurement-proofs');
    like $runner, qr{xt/proofs/\Q$_\E[.]lean}, "the proof runner includes $_"
      for qw(VerdictCore Verdict VerdictContracts);

    my $checker = source_text('xt/proofs/check.pl');
    like $checker, qr/verdict_rules\('VerdictRules'\)/, 'the checker compiles the production verdict rules';
    like $checker, qr/verify_axioms\( 'VerdictContracts', 'Verdict',/,
      'the checker verifies the axioms of the theorems';
    like $checker, qr/replayed\(qw\(VerdictCore VerdictRules Verdict VerdictContracts\)\)/,
      'the kernel replays the verdict model';
};

subtest 'the proof launcher hands the model of the table to the checker' => sub {
    my $listing  = PhysicalPath::temporary() . '/handed-over';
    my @launcher = ( 'sh', 'xt/bin/check-measurement-proofs', 'verdict-model.txt' );
    my $run      = stubbed_run( docker => $DOCKER, Cwd::getcwd(), \@launcher, HANDED_OVER => $listing );
    is [ $run->@{qw(exit timed_out stdout stderr)} ], [ 0, 0, "perl check.pl verdict-model.txt\n", q{} ],
      'the container runs the checker with the requested table';
    my %handed = map { $_ => 1 } split /\n/, -f $listing ? source_text($listing) : q{};
    ok $handed{$_}, "the container receives $_"
      for qw(VerdictCore.lean VerdictTable.lean verdict-model.txt check.pl ProofCounterexampleGate.pm);
    ok !$handed{'Rules.lean'}, 'a request for a table reads no rule from a source';
};

subtest 'the proof gate rejects a table that its model does not print' => sub {
    my $printed = "step 0 a\nstep 1 b\n";
    like checker_run( $printed, $printed, 0 )->{stdout}, qr/^Verified verdict-model[.]txt$/m,
      'the printed table is accepted';

    my %held = (
        'a changed row' => "step 0 a\nstep 1 c\n",
        'a missing row' => "step 0 a\n",
        'an added row'  => "step 0 a\nstep 1 b\nstep 2 c\n",
        'an empty file' => q{},
    );
    for my $what ( sort keys %held ) {
        my $run = checker_run( $held{$what}, $printed, 0 );
        like $run->{stderr}, qr/^verdict-model[.]txt differs from the table that VerdictTable prints$/m,
          "$what is refused";
        isnt $run->{exit}, 0, "$what fails the gate";
    }
    Gate::checked( 'wrong tables', scalar keys %held, at_least => 4 );
    like checker_run( $printed, $printed, 1 )->{stderr}, qr/^VerdictTable printed no complete table/m,
      'a model that fails while it prints is refused';

    my $requested = checker_run( q{}, $printed, 0, 'verdict-model.txt' );
    is [ $requested->@{qw(exit stdout stderr)} ], [ 0, $printed, q{} ], 'the checker prints the table on request';
    is checker_run( $printed, $printed, 0, 'another.txt' )->{stderr}, "usage: check.pl [verdict-model.txt]\n",
      'the checker knows one table';
};

done_testing;
