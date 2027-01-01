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

done_testing;
