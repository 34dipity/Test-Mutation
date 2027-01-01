import VerdictCore
import VerdictRules

/-!
# The verdict model with the rules of the Perl code

Each theorem instantiates `VerdictCore` with the rules of the code,
and it discharges by evaluation each rule that its proof uses.
The table of `VerdictTable` compares the rules of `Verdict.pm` with the behavior of the code.
`VerdictRules` reads the rules of the other modules from their source.
A change to one of these rules makes the evaluation fail at every theorem that depends on it.
The theorems on `sourceRules` with one changed rule show what each alternative rule breaks.
-/

namespace Verdict

open VerdictCore
open VerdictRules (tap stopFirst trialNeedsKilled tapFailureIsKept poolEndingIsRead detectorRestartsTheJob
  inventoryIsRead)

/-- The rules of `Verdict.pm`. -/
def verdict : Rules := sourceRules

/-! ## Theorems over every observation -/

/-- Stopping at the first decided status gives the state of every observation. -/
theorem stopAtFirstDecision (os : List Observation) :
    runUntilDecided verdict start os = runAll verdict os ∧
      (recorded verdict start os).foldl (step verdict) start = runAll verdict os ∧
      final verdict (runUntilDecided verdict start os) = final verdict (runAll verdict os) :=
  VerdictCore.stopAtFirstDecision verdict (by decide) os

/-- Observations after a decided prefix change nothing. -/
theorem laterObservationsChangeNothing (s : State) (pre post : List Observation) {st : Status}
    (h : (pre.foldl (step verdict) s).status = some st) :
    (pre ++ post).foldl (step verdict) s = pre.foldl (step verdict) s :=
  VerdictCore.laterObservationsChangeNothing verdict (by decide) s pre post h

/-- Removing every neutral observation leaves the final status unchanged. -/
theorem neutralObservationsDecideNothing (os : List Observation) :
    final verdict (runAll verdict os) = final verdict (runAll verdict (os.filter (fun o => !isNeutral o))) :=
  VerdictCore.neutralObservationsDecideNothing verdict (by decide) (by decide) (by decide) os

/-- One neutral observation changes at most the count of tests and the reason of `NoCoverage`. -/
theorem neutralInsertion (pre post : List Observation) (n : Observation) (hn : isNeutral n = true) :
    final verdict (runAll verdict (pre ++ n :: post)) = final verdict (runAll verdict (pre ++ post)) ∧
      uncounted (runAll verdict (pre ++ n :: post)) = uncounted (runAll verdict (pre ++ post)) ∧
      (runAll verdict (pre ++ n :: post)).served = (runAll verdict (pre ++ post)).served ∧
      (runAll verdict (pre ++ n :: post)).tests =
        (runAll verdict (pre ++ post)).tests + (if (runAll verdict pre).status = none then 1 else 0) ∧
      ((conclude verdict (runAll verdict (pre ++ n :: post))).status ≠ some .noCoverage →
        (conclude verdict (runAll verdict (pre ++ n :: post))).reason =
          (conclude verdict (runAll verdict (pre ++ post))).reason) :=
  VerdictCore.neutralInsertion verdict (by decide) (by decide) (by decide) pre post n hn

/-- Running a test that never loads the mutant changes no status. -/
theorem skippingATestThatNeverLoads (pre post : List Observation) (onMutant onOriginal : Observation)
    (p : NeverLoads onMutant onOriginal) (c : CleanBaseline onOriginal) :
    final verdict (runAll verdict (pre ++ onMutant :: post)) = final verdict (runAll verdict (pre ++ post)) :=
  VerdictCore.skippingATestThatNeverLoads verdict (by decide) (by decide) (by decide) pre post onMutant
    onOriginal p c

/-- A test that loads the mutant and passes changes the status at most from `NoCoverage` to `Survived`. -/
theorem skippingATestThatNeverReaches (pre post : List Observation) (o : Observation)
    (p : LoadsButNeverReaches o) :
    (final verdict (runAll verdict (pre ++ o :: post)) = final verdict (runAll verdict (pre ++ post)) ∨
        (final verdict (runAll verdict (pre ++ post)) = .noCoverage ∧
          final verdict (runAll verdict (pre ++ o :: post)) = .survived)) ∧
      (final verdict (runAll verdict (pre ++ o :: post))).role =
        (final verdict (runAll verdict (pre ++ post))).role :=
  VerdictCore.skippingATestThatNeverReaches verdict (by decide) (by decide) pre post o p

/-- The timeouts never exceed the budget, a state at the budget is decided,
and the budget of counted timeouts ends the work. -/
theorem timeoutBudget (os : List Observation) :
    (runAll verdict os).timeouts ≤ verdict.timeoutsTried ∧
      ((runAll verdict os).timeouts = verdict.timeoutsTried → (runAll verdict os).status ≠ none) ∧
      (verdict.timeoutsTried ≤ os.countP (countsAsTimeout verdict) → (runAll verdict os).status ≠ none) :=
  VerdictCore.timeoutBudget verdict (by decide) (by decide) (by decide) (by decide) os

/-- `step` never decides `Survived` or `NoCoverage`; only `conclude` gives them. -/
theorem stepNeverDecidesUndetected (os : List Observation) (st : Status)
    (h : (runAll verdict os).status = some st) : st.role ≠ .undetected :=
  VerdictCore.stepNeverDecidesUndetected verdict (by decide) os st h

/-- An observation that kills from the start kills from every undecided state. -/
theorem killedFromStart {o : Observation} (h : (step verdict start o).status = some .killed) {s : State}
    (hg : Good s) (hs : s.status = none) : (step verdict s o).status = some .killed :=
  VerdictCore.killedFromStart verdict h hg hs

/-- The flag of `failed_already` is monotone in the stream. -/
theorem failedStaysFailed (isDocument : List Tap.RawLine → Bool) (w : Tap.Reader) (xs zs : List Tap.RawLine)
    (h : Tap.failedAlready (Tap.takeLines tap isDocument w xs) = true) :
    Tap.failedAlready (Tap.takeLines tap isDocument w (xs ++ zs)) = true :=
  VerdictCore.Tap.failedStaysFailed (by decide) isDocument w xs zs h

/-- Once `failed_already` holds, every continuation of the stream fails. -/
theorem stopOnFailureKeepsTheVerdict (isDocument : List Tap.RawLine → Bool) (w : Tap.Reader)
    (xs : List Tap.RawLine) (h : Tap.failedAlready (Tap.takeLines tap isDocument w xs) = true)
    (zs : List Tap.RawLine) (rest : Tap.RawLine) (status : Nat) :
    Tap.passed tap isDocument (Tap.takeLines tap isDocument w (xs ++ zs)) rest status = false :=
  VerdictCore.Tap.stopOnFailureKeepsTheVerdict (by decide) isDocument w xs h zs rest status

/-- A reported failure ends a stopping test even in the turn that also reaches a limit. -/
theorem stopWinsTheTurn (deadlinePassed overflowed : Bool) :
    Tap.firstCause stopFirst true true deadlinePassed overflowed = some .stopped :=
  VerdictCore.Tap.stopWinsTheTurn (by decide) deadlinePassed overflowed

/-- A stopped test gives `fail`, and the same test run to its end never gives `pass`. -/
theorem stopOnFailureResult (isDocument : List Tap.RawLine → Bool) (w : Tap.Reader) (xs : List Tap.RawLine)
    (h : Tap.failedAlready (Tap.takeLines tap isDocument w xs) = true) (drained rest : List Tap.RawLine)
    (last last' : Tap.RawLine) (status status' : Nat) (deadlinePassed overflowed overlong overlong' : Bool)
    (cause : Option Tap.Cause) :
    Tap.ending (Tap.firstCause stopFirst true true deadlinePassed overflowed) overlong
        (Tap.passed tap isDocument (Tap.takeLines tap isDocument w (xs ++ drained)) last status) = .fail ∧
      Tap.ending cause overlong' (Tap.passed tap isDocument (Tap.takeLines tap isDocument w (xs ++ rest)) last'
        status') ≠ .pass :=
  VerdictCore.Tap.stopOnFailureResult (by decide) (by decide) isDocument w xs h drained rest last last' status
    status' deadlinePassed overflowed overlong overlong' cause

/-- Two mutants whose selected tests observe the same thing get the same state. -/
theorem sameObservationsSameVerdict (tests : List TestId) (observe₁ observe₂ : TestId → Observation)
    (sameCode : ∀ t ∈ tests, observe₁ t = observe₂ t) :
    runAll verdict (tests.map observe₁) = runAll verdict (tests.map observe₂) ∧
      final verdict (runAll verdict (tests.map observe₁)) = final verdict (runAll verdict (tests.map observe₂)) :=
  VerdictCore.sameObservationsSameVerdict verdict tests observe₁ observe₂ sameCode

/-- The score after `conclude_inventory` is the same for every order of the inventory. -/
theorem scoreIgnoresTheRepresentative {l₁ l₂ : List Entry} (h : l₁.Perm l₂) :
    scoreSides (dedup dedupUndetectedOnly (fun _ => false) l₁) =
      scoreSides (dedup dedupUndetectedOnly (fun _ => false) l₂) :=
  VerdictCore.scoreIgnoresTheRepresentative (by decide) h

/-- A trial never turns a `Killed` verdict into another status. -/
theorem detectorKeepsKilled (trial : Observation) (normal : List Observation)
    (h : final verdict (runAll verdict normal) = .killed) :
    final verdict (withDetector verdict trialNeedsKilled trial normal) = .killed :=
  VerdictCore.detectorKeepsKilled verdict (by decide) trial normal h

/-- A trial either gives `Killed` or leaves the state of the normal order. -/
theorem detectorOutcome (trial : Observation) (normal : List Observation) :
    final verdict (withDetector verdict trialNeedsKilled trial normal) = .killed ∨
      withDetector verdict trialNeedsKilled trial normal = runAll verdict normal :=
  VerdictCore.detectorOutcome verdict (by decide) trial normal

/-- A trial of one test of the normal order keeps `Survived` and `NoCoverage`. -/
theorem detectorKeepsUndetected (trial : Observation) (normal : List Observation) (hmem : trial ∈ normal)
    (hu : (final verdict (runAll verdict normal)).role = .undetected) :
    final verdict (withDetector verdict trialNeedsKilled trial normal) = final verdict (runAll verdict normal) :=
  VerdictCore.detectorKeepsUndetected verdict (by decide) (by decide) trial normal hmem hu

/-- Under determinism, a trial of a test of the normal order keeps an undetected status. -/
theorem detectorWithDeterminism (tests : List TestId) (observe : TestId → Observation) (d : TestId)
    (trial : Observation) (hd : d ∈ tests) (determinism : trial = observe d)
    (hu : (final verdict (runAll verdict (tests.map observe))).role = .undetected) :
    final verdict (withDetector verdict trialNeedsKilled trial (tests.map observe)) =
      final verdict (runAll verdict (tests.map observe)) :=
  VerdictCore.detectorWithDeterminism verdict (by decide) (by decide) tests observe d trial hd determinism hu

/-- A trial turns `Survived` into `Killed` only when the detector is outside the normal order
or determinism fails. -/
theorem detectorTurnsSurvivedIntoKilledOnlyIf (tests : List TestId) (observe : TestId → Observation)
    (d : TestId) (trial : Observation) (hs : final verdict (runAll verdict (tests.map observe)) = .survived)
    (hkill : final verdict (withDetector verdict trialNeedsKilled trial (tests.map observe)) = .killed) :
    d ∉ tests ∨ trial ≠ observe d :=
  VerdictCore.detectorTurnsSurvivedIntoKilledOnlyIf verdict (by decide) (by decide) tests observe d trial hs
    hkill

/-! ## What the general theorems leave open -/

/-- A neutral observation changes the reason of `NoCoverage` from `unreached` to `not-loaded`. -/
theorem neutralChangesTheCoverageReason :
    (conclude verdict (runAll verdict [])).reason = some .unreached ∧
      (conclude verdict (runAll verdict [quiet 0])).reason = some .notLoaded := by
  decide

/-- A line-mode run that skips a test that loads the mutant gives `NoCoverage` where running it gives `Survived`. -/
theorem lineModeSkipChangesTheStatus :
    final verdict (runAll verdict []) = .noCoverage ∧
      final verdict (runAll verdict [{ quiet 0 with served := true }]) = .survived := by
  decide

/-- A plan and a passing test pass, so `passed` is not constantly false. -/
theorem planThenPassingTestPasses :
    Tap.passed tap (fun _ => true) (Tap.takeLines tap (fun _ => true) Tap.initial
      [Tap.lineOf (.plan 1 []), Tap.lineOf (.test false (some 1) false)]) Tap.emptyLine 0 = true := by
  decide

/-- A plan after a failing test leaves the stream failed. -/
theorem planAfterFailureFails :
    Tap.failedAlready (Tap.takeLines tap (fun _ => true) Tap.initial [Tap.lineOf (.test true (some 1) false)]) =
        true ∧
      Tap.passed tap (fun _ => true) (Tap.takeLines tap (fun _ => true) Tap.initial
        [Tap.lineOf (.test true (some 1) false), Tap.lineOf (.plan 1 [])]) Tap.emptyLine 0 = false := by
  decide

/-- The representative still decides which undetected status the report shows. -/
theorem representativeDecidesTheShownStatus :
    dedup dedupUndetectedOnly (fun _ => false) [⟨0, some 7, .survived⟩, ⟨0, some 7, .noCoverage⟩] =
        [.survived, .ignored] ∧
      dedup dedupUndetectedOnly (fun _ => false) [⟨0, some 7, .noCoverage⟩, ⟨0, some 7, .survived⟩] =
        [.noCoverage, .ignored] := by
  decide

/-- The detector is test 2 of the normal order, which `_eligible_detector` admits.
A trial that times out leaves the `Killed` verdict of the normal order. -/
theorem timeoutTrialKeepsKilled :
    final verdict (runAll verdict [servedTimeout 0, servedFail 1, servedTimeout 2]) = .killed ∧
      final verdict (withDetector verdict trialNeedsKilled (servedTimeout 2)
        [servedTimeout 0, servedFail 1, servedTimeout 2]) = .killed := by
  decide

/-- A trial can turn `Timeout` into `Killed`. -/
theorem detectorTurnsTimeoutIntoKilled :
    final verdict (runAll verdict [servedTimeout 0, servedTimeout 1, servedFail 2]) = .timeout ∧
      final verdict (withDetector verdict trialNeedsKilled (servedFail 2)
        [servedTimeout 0, servedTimeout 1, servedFail 2]) = .killed := by
  decide

/-- A trial can turn `NoVerdict` into `Killed`. -/
theorem detectorTurnsNoVerdictIntoKilled :
    final verdict (runAll verdict [shimErrorAt 0, servedFail 1]) = .noVerdict ∧
      final verdict (withDetector verdict trialNeedsKilled (servedFail 1) [shimErrorAt 0, servedFail 1]) =
        .killed := by
  decide

/-! ## Pinned values and orders of the source -/

theorem timeoutsTriedIsTwo : verdict.timeoutsTried = 2 := by
  decide

theorem oneTimeoutThenFailKills : final verdict (runAll verdict [servedTimeout 0, servedFail 1]) = .killed := by
  decide

theorem twoTimeoutsEndTheWork :
    final verdict (runAll verdict [servedTimeout 0, servedTimeout 1, servedFail 2]) = .timeout := by
  decide

theorem anomalyBeforeBypass :
    (step verdict start { shimErrorAt 0 with bypassed := true }).reason = some .shimError := by
  decide

theorem bypassBeforeInvalidCall :
    (step verdict start { quiet 0 with bypassed := true, invalidCall := some 1 }).reason =
      some .loadedAroundHook := by
  decide

theorem invalidCallBeforeReadCheck :
    (step verdict start { quiet 0 with invalidCall := some 1, readCheck := some .fail }).status =
      some .compileError := by
  decide

theorem readCheckBeforeLimit :
    (step verdict start { quiet 0 with readCheck := some .fail, result := .timeout }).status = some .killed := by
  decide

theorem limitBeforeServed : (step verdict start (unservedTimeout 0)).timeouts = 1 := by
  decide

theorem unservedFailDecidesNothing :
    (step verdict start { quiet 0 with result := .fail, loadFailed := true, syntaxCheck := some .parse }).status =
      none := by
  decide

theorem loadFailureBeforeFail :
    (step verdict start { servedFail 0 with loadFailed := true, syntaxCheck := some .parse }).status =
      some .compileError := by
  decide

theorem conflictWaits :
    (step verdict start (conflictAt 0)).status = none ∧ final verdict (step verdict start (conflictAt 0)) = .noVerdict ∧
      (step verdict start (shimErrorAt 0)).status = some .noVerdict := by
  decide

theorem servedTimeoutOutranksUnserved :
    final verdict (runAll verdict [unservedTimeout 0, servedTimeout 1]) = .timeout ∧
      final verdict (runAll verdict [servedTimeout 0, unservedTimeout 1]) = .timeout := by
  decide

/-- A conflicting test replaces a waiting timeout, and a later timeout replaces a waiting conflict. -/
theorem conflictAndTimeoutOrder :
    final verdict (runAll verdict [servedTimeout 0, conflictAt 1]) = .noVerdict ∧
      final verdict (runAll verdict [conflictAt 1, servedTimeout 0]) = .timeout := by
  decide

theorem survivedNeedsALoad :
    final verdict (runAll verdict [{ quiet 0 with served := true }]) = .survived ∧
      final verdict (runAll verdict [quiet 0]) = .noCoverage := by
  decide

/-! ## What each alternative rule breaks -/

/-- Without the guard of `step`, a later observation overrides a decided status. -/
theorem guardKeepsTheFirstDecision :
    final { sourceRules with decidedGuard := false } (runUntilDecided { sourceRules with decidedGuard := false } start
        [servedFail 0, shimErrorAt 1]) = .killed ∧
      final { sourceRules with decidedGuard := false }
        (runAll { sourceRules with decidedGuard := false } [servedFail 0, shimErrorAt 1]) = .noVerdict := by
  decide

/-- With the wait swapped, a conflict of tests ends the work and a shim error waits for a later test. -/
theorem conflictWaitKeepsTheWorkOpen :
    (step { sourceRules with conflictWaits := false } start (conflictAt 0)).status = some .noVerdict ∧
      (step { sourceRules with conflictWaits := false } start (shimErrorAt 0)).status = none := by
  decide

/-- A limit that `step` checks after the load ignores a timeout before the load. -/
theorem limitBeforeLoadCountsTheTimeout :
    (step { sourceRules with limitBeforeLoad := false } start (unservedTimeout 0)).timeouts = 0 := by
  decide

/-- A failing result that decides before the failed load counts a compile error as a detection. -/
theorem loadFailureFirstKeepsTheCompileError :
    (step { sourceRules with loadFailureFirst := false } start
      { servedFail 0 with loadFailed := true, syntaxCheck := some .parse }).status = some .killed := by
  decide

/-- A later timeout that always replaces the waiting one hides a timeout after the load. -/
theorem keptWaitingOutranksALaterTimeout :
    final { sourceRules with timeoutKeepsWaiting := false }
      (runAll { sourceRules with timeoutKeepsWaiting := false } [servedTimeout 0, unservedTimeout 1]) =
        .noVerdict := by
  decide

/-- A `served` flag set before the return of a test that never loaded the mutant makes the test decide `Survived`. -/
theorem servedAfterLoadKeepsSkipsNeutral :
    isNeutral (quiet 0) = true ∧
      final { sourceRules with servedAfterLoad := false } (runAll { sourceRules with servedAfterLoad := false }
        [quiet 0]) = .survived ∧
      final { sourceRules with servedAfterLoad := false } (runAll { sourceRules with servedAfterLoad := false } []) =
        .noCoverage := by
  decide

/-- A `conclude` that reads the count of tests gives `Survived` to a mutant that no test loaded. -/
theorem survivedNeedsLoadKeepsSkipsNeutral :
    final { sourceRules with survivedNeedsLoad := false } (runAll { sourceRules with survivedNeedsLoad := false }
        [quiet 0]) = .survived ∧
      final { sourceRules with survivedNeedsLoad := false } (runAll { sourceRules with survivedNeedsLoad := false }
        []) = .noCoverage := by
  decide

/-- An uncounted timeout leaves three timeouts undecided. -/
theorem countedTimeoutsEndTheWork :
    (runAll { sourceRules with timeoutStep := 0 } [servedTimeout 0, servedTimeout 1, servedTimeout 2]).status =
      none := by
  decide

/-- Waiting at the budget lets the count pass it. -/
theorem waitingBelowTheBudgetKeepsIt :
    (runAll { sourceRules with waitsBelowBudget := false }
      [servedTimeout 0, servedTimeout 1, servedTimeout 2]).timeouts = 3 := by
  decide

/-- A budget of zero is exceeded by the first timeout. -/
theorem positiveBudgetKeepsIt : (runAll { sourceRules with timeoutsTried := 0 } [servedTimeout 0]).timeouts = 1 := by
  decide

/-- A plan row that leaves a failed stream lets a failing test pass. -/
theorem failedRowsKeepTheFailure :
    Tap.passed { rows := fun k => if k = .plan then [.planned, .planned, .failed, .closed, .failed, .closed]
        else Tap.sourceRows k, heldBytes := 1048576 } (fun _ => true)
      (Tap.takeLines { rows := fun k => if k = .plan then [.planned, .planned, .failed, .closed, .failed, .closed]
          else Tap.sourceRows k, heldBytes := 1048576 } (fun _ => true) Tap.initial
        [Tap.lineOf (.test true (some 1) false), Tap.lineOf (.plan 1 [])]) Tap.emptyLine 0 = true := by
  decide

/-- Checking the deadline first ends a failed test as a timeout. -/
theorem stopFirstKeepsTheFailure :
    Tap.ending (Tap.firstCause false true true true false) false false = .timeout := by
  decide

/-- Grouping a detected entry makes the score depend on the order of the inventory. -/
theorem undetectedGroupsKeepTheScore :
    scoreSides (dedup false (fun _ => false) [⟨0, some 7, .killed⟩, ⟨0, some 7, .survived⟩]) = (1, 0) ∧
      scoreSides (dedup false (fun _ => false) [⟨0, some 7, .survived⟩, ⟨0, some 7, .killed⟩]) = (0, 1) := by
  decide

/-- Recording a trial that did not conclude `Killed` spends the budget and loses a `Killed` verdict. -/
theorem trialNeedsKilledKeepsKilled :
    final sourceRules (runAll sourceRules [servedTimeout 0, servedFail 1, servedTimeout 2]) = .killed ∧
      final sourceRules (withDetector sourceRules false (servedTimeout 2)
        [servedTimeout 0, servedFail 1, servedTimeout 2]) = .timeout := by
  decide

/-! ## Rules that the model reads from the source -/

theorem tapFailureIsSourceBound : tapFailureIsKept = true := by
  decide

theorem poolEndingIsSourceBound : poolEndingIsRead = true := by
  decide

theorem detectorIsSourceBound : detectorRestartsTheJob = true := by
  decide

theorem inventoryIsSourceBound : inventoryIsRead = true := by
  decide

/-- The generated rules equal the rules of the source when the model was written. -/
theorem productionVerdictRulesAreSourceBound :
    Tap.kinds.all (fun k => tap.rows k == Tap.sourceRows k) = true ∧ tap.heldBytes = 1048576 ∧
      stopFirst = true ∧ trialNeedsKilled = true ∧ tapFailureIsKept = true ∧ poolEndingIsRead = true ∧
      detectorRestartsTheJob = true ∧ inventoryIsRead = true := by
  decide

end Verdict
