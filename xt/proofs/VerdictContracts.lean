import Verdict

open VerdictCore
open Verdict (verdict)

example (tests : List TestId) (observe : TestId → Observation) (skipped : Observation) (original : Observation)
    (p : NeverLoads skipped original) (c : CleanBaseline original) :
    final verdict (runAll verdict (tests.map observe ++ [skipped])) =
      final verdict (runAll verdict (tests.map observe)) := by
  have h := Verdict.skippingATestThatNeverLoads (tests.map observe) [] skipped original p c
  simpa using h

example (os : List Observation) :
    final verdict (runUntilDecided verdict start os) = final verdict (runAll verdict os) :=
  (Verdict.stopAtFirstDecision os).2.2

example (os : List Observation) (h : 2 ≤ os.countP (countsAsTimeout verdict)) :
    (runAll verdict os).status ≠ none :=
  (Verdict.timeoutBudget os).2.2 (by rw [Verdict.timeoutsTriedIsTwo]; exact h)

#print axioms Verdict.stopAtFirstDecision
#print axioms Verdict.laterObservationsChangeNothing
#print axioms Verdict.neutralObservationsDecideNothing
#print axioms Verdict.neutralInsertion
#print axioms Verdict.skippingATestThatNeverLoads
#print axioms Verdict.skippingATestThatNeverReaches
#print axioms Verdict.timeoutBudget
#print axioms Verdict.stepNeverDecidesUndetected
#print axioms Verdict.killedFromStart
#print axioms Verdict.failedStaysFailed
#print axioms Verdict.stopOnFailureKeepsTheVerdict
#print axioms Verdict.stopWinsTheTurn
#print axioms Verdict.stopOnFailureResult
#print axioms Verdict.sameObservationsSameVerdict
#print axioms Verdict.scoreIgnoresTheRepresentative
#print axioms Verdict.detectorKeepsKilled
#print axioms Verdict.detectorOutcome
#print axioms Verdict.detectorKeepsUndetected
#print axioms Verdict.detectorWithDeterminism
#print axioms Verdict.detectorTurnsSurvivedIntoKilledOnlyIf
#print axioms Verdict.neutralChangesTheCoverageReason
#print axioms Verdict.lineModeSkipChangesTheStatus
#print axioms Verdict.planThenPassingTestPasses
#print axioms Verdict.planAfterFailureFails
#print axioms Verdict.representativeDecidesTheShownStatus
#print axioms Verdict.timeoutTrialKeepsKilled
#print axioms Verdict.detectorTurnsTimeoutIntoKilled
#print axioms Verdict.detectorTurnsNoVerdictIntoKilled
#print axioms Verdict.timeoutsTriedIsTwo
#print axioms Verdict.oneTimeoutThenFailKills
#print axioms Verdict.twoTimeoutsEndTheWork
#print axioms Verdict.anomalyBeforeBypass
#print axioms Verdict.bypassBeforeInvalidCall
#print axioms Verdict.invalidCallBeforeReadCheck
#print axioms Verdict.readCheckBeforeLimit
#print axioms Verdict.limitBeforeServed
#print axioms Verdict.unservedFailDecidesNothing
#print axioms Verdict.loadFailureBeforeFail
#print axioms Verdict.conflictWaits
#print axioms Verdict.servedTimeoutOutranksUnserved
#print axioms Verdict.conflictAndTimeoutOrder
#print axioms Verdict.survivedNeedsALoad
#print axioms Verdict.guardKeepsTheFirstDecision
#print axioms Verdict.conflictWaitKeepsTheWorkOpen
#print axioms Verdict.limitBeforeLoadCountsTheTimeout
#print axioms Verdict.loadFailureFirstKeepsTheCompileError
#print axioms Verdict.keptWaitingOutranksALaterTimeout
#print axioms Verdict.servedAfterLoadKeepsSkipsNeutral
#print axioms Verdict.survivedNeedsLoadKeepsSkipsNeutral
#print axioms Verdict.countedTimeoutsEndTheWork
#print axioms Verdict.waitingBelowTheBudgetKeepsIt
#print axioms Verdict.positiveBudgetKeepsIt
#print axioms Verdict.failedRowsKeepTheFailure
#print axioms Verdict.stopFirstKeepsTheFailure
#print axioms Verdict.undetectedGroupsKeepTheScore
#print axioms Verdict.trialNeedsKilledKeepsKilled
#print axioms Verdict.tapFailureIsSourceBound
#print axioms Verdict.poolEndingIsSourceBound
#print axioms Verdict.detectorIsSourceBound
#print axioms Verdict.inventoryIsSourceBound
#print axioms Verdict.productionVerdictRulesAreSourceBound
