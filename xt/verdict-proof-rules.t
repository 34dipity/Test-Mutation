use v5.36;
use Test2::V0;
use lib 't/lib', 'xt/lib';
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

sub source_text ($path) {
    return Test::Mutation::Source::read_bytes($path);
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

done_testing;
