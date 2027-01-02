/-!
# A model of how `Test::Mutation::Verdict` decides the status of a mutant

The model specifies `lib/Test/Mutation/Verdict.pm`.
It also describes the parts of `Tap.pm`, `Pool.pm`, `Runner.pm`, and `Score.pm` that decide
what one test observation contributes to the status of a mutant.
Each definition names the Perl code that it mirrors.
The rules are parameters, and each theorem takes as hypotheses the rules that its proof uses.
`sourceRules` and `dedupUndetectedOnly` hold the rules of `Verdict.pm`.
`VerdictTable` prints what these rules do, and `t/unit/verdict-model.t` runs the Perl code on every printed row.
`VerdictRules` supplies the rules of the other modules from the Perl text.
Every empirical premise is a hypothesis too.
The model drops every `detail` text and abstracts test paths, function names, and digests as natural numbers.
-/

namespace VerdictCore

/-! ## Observations and states -/

/-- A test path, which the model needs only as an identity. -/
abbrev TestId := Nat

/-- The statuses of the catalog in `Status.pm`. -/
inductive Status where
  | killed
  | survived
  | noCoverage
  | timeout
  | compileError
  | noVerdict
  | ignored
  | pending
  deriving DecidableEq, Repr

/-- The sides of the score in `Status.pm`. -/
inductive Role where
  | detected
  | undetected
  | outside
  deriving DecidableEq, Repr

/-- The role column of the catalog in `Status.pm`. -/
def Status.role : Status → Role
  | .killed => .detected
  | .survived => .undetected
  | .noCoverage => .undetected
  | .timeout => .outside
  | .compileError => .outside
  | .noVerdict => .outside
  | .ignored => .outside
  | .pending => .outside

/-- The reasons of the catalog in `Status.pm`. -/
inductive Reason where
  | unreached
  | notLoaded
  | timeLimit
  | outputLimit
  | parse
  | compilePhase
  | standalone
  | loadedAroundHook
  | outsideCopy
  | noRecord
  | shimError
  | unstableTest
  | conflictingTest
  | projectChanged
  | buildCopyNotUpdated
  | slotNotRestored
  | suppressed
  | sameCodeAsOriginal
  | sameCodeAsMutant
  | interrupted
  deriving DecidableEq, Repr

/-- `result` of a `TestObservation` in `Types.pm`. -/
inductive Result where
  | pass
  | fail
  | timeout
  | overflow
  deriving DecidableEq, Repr

/-- `read_check` of a `TestObservation` in `Types.pm`. -/
inductive ReadCheck where
  | pass
  | fail
  | timeout
  | overflow
  | compileError
  deriving DecidableEq, Repr

/-- `syntax` of a `TestObservation` in `Types.pm`: `ok` or the kind of compile error that a check found. -/
inductive SyntaxCheck where
  | ok
  | parse
  | compilePhase
  | standalone
  deriving DecidableEq, Repr

/-- The reason that a kind of compile error carries.
`ok` is no reason, and the type check of `step` dies when a decision carries it. -/
def SyntaxCheck.reason : SyntaxCheck → Option Reason
  | .ok => none
  | .parse => some .parse
  | .compilePhase => some .compilePhase
  | .standalone => some .standalone

/-- The two limits of the pool. -/
inductive Limit where
  | time
  | output
  deriving DecidableEq, Repr

/-- `%LIMIT` in `Verdict.pm`. -/
def Limit.reason : Limit → Reason
  | .time => .timeLimit
  | .output => .outputLimit

/-- `limit` in `Verdict.pm`. -/
def limit : Result → Option Limit
  | .timeout => some .time
  | .overflow => some .output
  | .pass => none
  | .fail => none

/-- `TestObservation` in `Types.pm` without the text of an anomaly. -/
structure Observation where
  test : TestId
  result : Result
  served : Bool
  loadFailed : Bool
  bypassed : Bool
  /-- The reason of `anomaly`. -/
  anomaly : Option Reason
  /-- The introduced function that `invalid_call` names. -/
  invalidCall : Option Nat
  readCheck : Option ReadCheck
  syntaxCheck : Option SyntaxCheck
  deriving DecidableEq, Repr

/-- `$WAITING` in `Verdict.pm` without `detail`. -/
structure Waiting where
  status : Status
  by_ : TestId
  reason : Reason
  deriving DecidableEq, Repr

/-- `$STATE` in `Verdict.pm` without `detail`. -/
structure State where
  status : Option Status
  served : Bool
  tests : Nat
  by_ : Option TestId
  reason : Option Reason
  waiting : Option Waiting
  timeouts : Nat
  deriving DecidableEq, Repr

/-- `start` in `Verdict.pm`. -/
def start : State :=
  { status := none, served := false, tests := 0, by_ := none, reason := none, waiting := none,
    timeouts := 0 }

/-! ## The rules of a verdict -/

/-- The rules of `step`, `_timed_out`, and `conclude` in `Verdict.pm`.
Each flag holds for the code, and its negation describes the rule that one edit gives. -/
structure Rules where
  /-- `$TIMEOUTS_TRIED`. -/
  timeoutsTried : Nat
  /-- `step` returns a decided state as it is; without the guard every observation applies. -/
  decidedGuard : Bool
  /-- Only a `conflicting-test` anomaly waits; the negation makes every other anomaly wait. -/
  conflictWaits : Bool
  /-- `step` checks a limit before the load; the negation ignores a limit of a test that never loaded the mutant. -/
  limitBeforeLoad : Bool
  /-- `step` sets `served` after the return of a test that never loaded the mutant;
  the negation sets it for that test too. -/
  servedAfterLoad : Bool
  /-- A failed load decides before a failing result; the negation lets a failing result decide first. -/
  loadFailureFirst : Bool
  /-- `_timed_out` keeps the waiting value unless a timeout after the load replaces a value that is no timeout;
  the negation always replaces it. -/
  timeoutKeepsWaiting : Bool
  /-- The amount by which `_timed_out` counts a timeout. -/
  timeoutStep : Nat
  /-- `_timed_out` waits while the count stays below the budget; the negation waits at the budget too. -/
  waitsBelowBudget : Bool
  /-- `conclude` gives `Survived` only after a load; the negation reads the count of tests. -/
  survivedNeedsLoad : Bool
  deriving DecidableEq, Repr

/-- The rules of `Verdict.pm`, which the table of `VerdictTable` compares with the behavior of the code. -/
def sourceRules : Rules :=
  { timeoutsTried := 2, decidedGuard := true, conflictWaits := true, limitBeforeLoad := true,
    servedAfterLoad := true, loadFailureFirst := true, timeoutKeepsWaiting := true, timeoutStep := 1,
    waitsBelowBudget := true, survivedNeedsLoad := true }

/-- `conclude_inventory` groups undetected entries alone; the negation groups every entry with a digest.
The same table compares this rule with the code. -/
def dedupUndetectedOnly : Bool := true

/-! ## The transition -/

/-- What `conclude` reads as a load. -/
def loaded (r : Rules) (s : State) : Bool :=
  if r.survivedNeedsLoad then s.served else s.tests != 0

/-- `conclude` in `Verdict.pm`. -/
def conclude (r : Rules) (s : State) : State :=
  match s.status with
  | some _ => s
  | none =>
    match s.waiting with
    | some w =>
      { s with status := some w.status, by_ := some w.by_, reason := some w.reason, waiting := none }
    | none =>
      if loaded r s then { s with status := some .survived }
      else
        { s with status := some .noCoverage,
                 reason := some (if s.tests = 0 then .unreached else .notLoaded) }

/-- `final` in `Verdict.pm`.
`conclude` always sets a status, so the last arm is unreachable. -/
def final (r : Rules) (s : State) : Status :=
  match (conclude r s).status with
  | some st => st
  | none => .noVerdict

/-- The waiting value of one timeout in `_timed_out`. -/
def timeoutResult (test : TestId) (served : Bool) (l : Limit) : Waiting :=
  if served then ⟨.timeout, test, l.reason⟩ else ⟨.noVerdict, test, .unstableTest⟩

/-- The waiting value that `_timed_out` keeps. -/
def keepWaiting (r : Rules) (current : Option Waiting) (result : Waiting) (served : Bool) : Waiting :=
  match current with
  | none => result
  | some w => if r.timeoutKeepsWaiting = false ∨ (served = true ∧ w.status ≠ .timeout) then result else w

/-- Whether `_timed_out` waits after the given count of timeouts. -/
def waits (r : Rules) (count : Nat) : Bool :=
  if r.waitsBelowBudget then decide (count < r.timeoutsTried) else decide (count ≤ r.timeoutsTried)

/-- `_timed_out` in `Verdict.pm`. -/
def timedOut (r : Rules) (next : State) (test : TestId) (served : Bool) (l : Limit) : State :=
  let state :=
    { next with waiting := some (keepWaiting r next.waiting (timeoutResult test served l) served),
                timeouts := next.timeouts + r.timeoutStep }
  if waits r state.timeouts then state else conclude r state

/-- The statuses that `step` decides directly. -/
inductive Decision where
  | killed
  | compileError
  | noVerdict
  deriving DecidableEq, Repr

def Decision.status : Decision → Status
  | .killed => .killed
  | .compileError => .compileError
  | .noVerdict => .noVerdict

/-- What one observation does to an undecided state.
The branch of `step` depends on the observation alone, and `classify` keeps the order of its checks. -/
inductive Effect where
  /-- `$decide`; `servedFirst` records that `step` set `served` before it decided. -/
  | decided (d : Decision) (reason : Option Reason) (servedFirst : Bool)
  /-- An anomaly that waits. -/
  | conflict (reason : Reason)
  /-- A test that the pool ended at a limit. -/
  | limit (served : Bool) (l : Limit)
  /-- A test that never loaded the mutant. -/
  | unserved
  /-- A test that loaded the mutant and passed. -/
  | servedPass
  deriving DecidableEq, Repr

/-- The return of `step` for a test that never loaded the mutant. -/
def unservedEffect (r : Rules) : Effect :=
  if r.servedAfterLoad then .unserved else .servedPass

/-- The checks of `step` after the read check, from the limit on.
A served test that failed to load without a syntax check dies in the source, and the model reads it as `ok`. -/
def afterChecks (r : Rules) (o : Observation) : Effect :=
  if r.limitBeforeLoad = false ∧ o.served = false then unservedEffect r
  else
    match limit o.result with
    | some l => .limit o.served l
    | none =>
      if o.served = false then unservedEffect r
      else if o.loadFailed = true ∧ (r.loadFailureFirst = true ∨ o.result ≠ .fail) ∧ o.syntaxCheck ≠ none ∧
          o.syntaxCheck ≠ some .ok then
        .decided .compileError (o.syntaxCheck.bind SyntaxCheck.reason) true
      else if o.result = .fail then .decided .killed none true
      else .servedPass

/-- The checks of `step` in their order. -/
def classify (r : Rules) (o : Observation) : Effect :=
  match o.anomaly with
  | some x =>
    if decide (x = .conflictingTest) = r.conflictWaits then .conflict x else .decided .noVerdict (some x) false
  | none =>
    if o.bypassed = true then .decided .noVerdict (some .loadedAroundHook) false
    else
      match o.invalidCall with
      | some _ => .decided .compileError (some .parse) false
      | none =>
        match o.readCheck with
        | some .compileError => .decided .compileError (o.syntaxCheck.bind SyntaxCheck.reason) false
        | some .fail => .decided .killed none false
        | some _ => .decided .noVerdict (some .unstableTest) false
        | none => afterChecks r o

/-- `$decide` in `step`. -/
def decideAs (next : State) (test : TestId) (status : Status) (reason : Option Reason) : State :=
  { next with status := some status, reason := reason, by_ := some test, waiting := none }

/-- The state that an effect leaves, from `%next` of `step`. -/
def applyEffect (r : Rules) (next : State) (test : TestId) : Effect → State
  | .decided d reason servedFirst =>
    decideAs { next with served := next.served || servedFirst } test d.status reason
  | .conflict reason => { next with waiting := some ⟨.noVerdict, test, reason⟩ }
  | .limit served l => timedOut r next test served l
  | .unserved => next
  | .servedPass => { next with served := true }

/-- `step` in `Verdict.pm`. -/
def step (r : Rules) (s : State) (o : Observation) : State :=
  if r.decidedGuard = true ∧ s.status.isSome = true then s
  else applyEffect r { s with tests := s.tests + 1 } o.test (classify r o)

/-- The state of one attempt, as `_observed_verdict` folds it. -/
def runAll (r : Rules) (os : List Observation) : State :=
  os.foldl (step r) start

/-- The runner: `_after_task` in `Runner.pm` runs the next test only while the state is undecided. -/
def runUntilDecided (r : Rules) : State → List Observation → State
  | s, [] => s
  | s, o :: os =>
    match (step r s o).status with
    | some _ => step r s o
    | none => runUntilDecided r (step r s o) os

/-- The observations that `_record_observation` in `Runner.pm` records for one attempt. -/
def recorded (r : Rules) : State → List Observation → List Observation
  | _, [] => []
  | s, o :: os =>
    match (step r s o).status with
    | some _ => [o]
    | none => o :: recorded r (step r s o) os

/-! ## Frame lemmas -/

theorem step_of_decided {r : Rules} (hg : r.decidedGuard = true) {s : State} {st : Status}
    (h : s.status = some st) (o : Observation) : step r s o = s := by
  simp [step, hg, h]

theorem step_of_undecided (r : Rules) {s : State} (h : s.status = none) (o : Observation) :
    step r s o = applyEffect r { s with tests := s.tests + 1 } o.test (classify r o) := by
  simp [step, h]

theorem foldl_of_decided {r : Rules} (hg : r.decidedGuard = true) {s : State} {st : Status}
    (h : s.status = some st) (os : List Observation) : os.foldl (step r) s = s := by
  induction os with
  | nil => rfl
  | cons o os ih => rw [List.foldl_cons, step_of_decided hg h, ih]

theorem final_of_decided (r : Rules) {s : State} {st : Status} (h : s.status = some st) :
    final r s = st := by
  simp [final, conclude, h]

theorem conclude_served (r : Rules) (s : State) : (conclude r s).served = s.served := by
  unfold conclude
  split
  · rfl
  · split
    · rfl
    · split <;> rfl

/-- `_timed_out` on an undecided state, with the inner `conclude` resolved:
the waiting value is always defined there, so `conclude` never reads `served` or `tests`. -/
theorem timedOut_eq (r : Rules) (n : State) (hs : n.status = none) (t : TestId) (sv : Bool) (l : Limit) :
    timedOut r n t sv l =
      if waits r (n.timeouts + r.timeoutStep) then
        { n with waiting := some (keepWaiting r n.waiting (timeoutResult t sv l) sv),
                 timeouts := n.timeouts + r.timeoutStep }
      else
        { n with status := some (keepWaiting r n.waiting (timeoutResult t sv l) sv).status,
                 by_ := some (keepWaiting r n.waiting (timeoutResult t sv l) sv).by_,
                 reason := some (keepWaiting r n.waiting (timeoutResult t sv l) sv).reason,
                 waiting := none,
                 timeouts := n.timeouts + r.timeoutStep } := by
  obtain ⟨st, sv', k, b, rs, w, m⟩ := n
  simp only at hs
  subst hs
  rfl

/-! ## A decided state absorbs every later observation -/

theorem runUntilDecided_eq_foldl {r : Rules} (hg : r.decidedGuard = true) (os : List Observation) :
    ∀ s, runUntilDecided r s os = os.foldl (step r) s := by
  induction os with
  | nil => intro s; rfl
  | cons o os ih =>
    intro s
    rw [List.foldl_cons]
    cases h : (step r s o).status with
    | none => simp [runUntilDecided, h, ih]
    | some st => simp [runUntilDecided, h, foldl_of_decided hg h]

theorem recorded_foldl {r : Rules} (hg : r.decidedGuard = true) (os : List Observation) :
    ∀ s, (recorded r s os).foldl (step r) s = os.foldl (step r) s := by
  induction os with
  | nil => intro s; rfl
  | cons o os ih =>
    intro s
    rw [List.foldl_cons]
    cases h : (step r s o).status with
    | none => simp [recorded, h, ih]
    | some st => simp [recorded, h, foldl_of_decided hg h]

/-- Stopping at the first decided status gives the state of every observation,
and the observations that the runner records fold to that state again. -/
theorem stopAtFirstDecision (r : Rules) (hg : r.decidedGuard = true) (os : List Observation) :
    runUntilDecided r start os = runAll r os ∧
      (recorded r start os).foldl (step r) start = runAll r os ∧
      final r (runUntilDecided r start os) = final r (runAll r os) := by
  refine ⟨runUntilDecided_eq_foldl hg os start, recorded_foldl hg os start, ?_⟩
  rw [runUntilDecided_eq_foldl hg os start]
  rfl

/-- The prefix form: observations after a decided prefix change nothing. -/
theorem laterObservationsChangeNothing (r : Rules) (hg : r.decidedGuard = true) (s : State)
    (pre post : List Observation) {st : Status} (h : (pre.foldl (step r) s).status = some st) :
    (pre ++ post).foldl (step r) s = pre.foldl (step r) s := by
  rw [List.foldl_append, foldl_of_decided hg h]

/-! ## States that agree except for their counters -/

/-- The state without the two fields that a skipped test can change. -/
def uncounted (s : State) : State :=
  { s with tests := 0, served := false }

theorem status_eq_of_uncounted {s t : State} (h : uncounted s = uncounted t) : s.status = t.status :=
  by have h' := congrArg State.status h; exact h'

theorem waiting_eq_of_uncounted {s t : State} (h : uncounted s = uncounted t) : s.waiting = t.waiting :=
  by have h' := congrArg State.waiting h; exact h'

def Effect.serves : Effect → Bool
  | .decided _ _ b => b
  | .servedPass => true
  | _ => false

def Effect.isLimit : Effect → Bool
  | .limit _ _ => true
  | _ => false

theorem uncounted_applyEffect (r : Rules) (n : State) (hs : n.status = none) (t : TestId) (e : Effect) :
    uncounted (applyEffect r n t e) = uncounted (applyEffect r (uncounted n) t e) := by
  cases e with
  | decided d rs b => rfl
  | conflict rs => rfl
  | limit sv l =>
    simp only [applyEffect]
    rw [timedOut_eq r n hs, timedOut_eq r (uncounted n) hs]
    by_cases hc : waits r (n.timeouts + r.timeoutStep) = true
    · simp [hc, uncounted]
    · simp [hc, uncounted]
  | unserved => rfl
  | servedPass => rfl

theorem uncounted_applyEffect_congr (r : Rules) {n₁ n₂ : State} (h₁ : n₁.status = none)
    (h₂ : n₂.status = none) (he : uncounted n₁ = uncounted n₂) (t : TestId) (e : Effect) :
    uncounted (applyEffect r n₁ t e) = uncounted (applyEffect r n₂ t e) := by
  rw [uncounted_applyEffect r n₁ h₁, uncounted_applyEffect r n₂ h₂, he]

theorem uncounted_step {r : Rules} (hg : r.decidedGuard = true) (s : State) (o : Observation) :
    uncounted (step r s o) = uncounted (step r (uncounted s) o) := by
  cases hs : s.status with
  | some st =>
    rw [step_of_decided hg hs, step_of_decided hg (s := uncounted s) hs]
    rfl
  | none =>
    rw [step_of_undecided r hs, step_of_undecided r (s := uncounted s) hs]
    apply uncounted_applyEffect_congr r
    · exact hs
    · exact hs
    · rfl

theorem applyEffect_served (r : Rules) (n : State) (t : TestId) (e : Effect) :
    (applyEffect r n t e).served = (n.served || e.serves) := by
  cases e with
  | decided d rs b => rfl
  | conflict rs => simp [applyEffect, Effect.serves]
  | limit sv l =>
    simp only [applyEffect, timedOut, Effect.serves, Bool.or_false]
    split
    · rfl
    · rw [conclude_served]
  | unserved => simp [applyEffect, Effect.serves]
  | servedPass => simp [applyEffect, Effect.serves]

theorem step_served {r : Rules} (hg : r.decidedGuard = true) (s : State) (o : Observation) :
    (step r s o).served = (s.served || (s.status.isNone && (classify r o).serves)) := by
  cases hs : s.status with
  | some st => rw [step_of_decided hg hs]; simp
  | none => rw [step_of_undecided r hs, applyEffect_served]; simp

theorem applyEffect_tests (r : Rules) (n : State) (hs : n.status = none) (t : TestId) (e : Effect) :
    (applyEffect r n t e).tests = n.tests := by
  cases e with
  | limit sv l =>
    simp only [applyEffect]
    rw [timedOut_eq r n hs]
    split <;> rfl
  | decided d rs b => rfl
  | conflict rs => rfl
  | unserved => rfl
  | servedPass => rfl

theorem step_tests {r : Rules} (hg : r.decidedGuard = true) (s : State) (o : Observation) :
    (step r s o).tests = s.tests + (if s.status = none then 1 else 0) := by
  cases hs : s.status with
  | some st => rw [step_of_decided hg hs]; simp
  | none =>
    rw [step_of_undecided r hs, applyEffect_tests r { s with tests := s.tests + 1 } hs]
    simp

/-- Two states that differ at most in the count of tests. -/
def Agree (s t : State) : Prop :=
  uncounted s = uncounted t ∧ s.served = t.served

theorem Agree.trans {a b c : State} (h₁ : Agree a b) (h₂ : Agree b c) : Agree a c :=
  ⟨h₁.1.trans h₂.1, h₁.2.trans h₂.2⟩

theorem step_agree {r : Rules} (hg : r.decidedGuard = true) {s t : State} (h : Agree s t) (o : Observation) :
    Agree (step r s o) (step r t o) := by
  refine ⟨?_, ?_⟩
  · rw [uncounted_step hg s, uncounted_step hg t, h.1]
  · rw [step_served hg, step_served hg, h.2, status_eq_of_uncounted h.1]

theorem foldl_agree {r : Rules} (hg : r.decidedGuard = true) (os : List Observation) :
    ∀ s t, Agree s t → Agree (os.foldl (step r) s) (os.foldl (step r) t) := by
  induction os with
  | nil => intro s t h; exact h
  | cons o os ih => intro s t h; exact ih _ _ (step_agree hg h o)

theorem foldl_shift {r : Rules} (hg : r.decidedGuard = true) (os : List Observation) :
    ∀ (s t : State) (k : Nat), Agree s t → s.tests = t.tests + k →
      (os.foldl (step r) s).tests = (os.foldl (step r) t).tests + k := by
  induction os with
  | nil => intro s t k _ h; exact h
  | cons o os ih =>
    intro s t k ha h
    simp only [List.foldl_cons]
    apply ih _ _ _ (step_agree hg ha o)
    rw [step_tests hg, step_tests hg, status_eq_of_uncounted ha.1, h]
    by_cases hc : t.status = none <;> simp [hc] <;> omega

theorem conclude_agree {r : Rules} (hc : r.survivedNeedsLoad = true) {a b : State} (h : Agree a b) :
    (conclude r a).status = (conclude r b).status ∧ (conclude r a).by_ = (conclude r b).by_ ∧
      ((conclude r a).status ≠ some .noCoverage → (conclude r a).reason = (conclude r b).reason) := by
  obtain ⟨he, hsv⟩ := h
  have hst := status_eq_of_uncounted he
  have hw := waiting_eq_of_uncounted he
  have hb : a.by_ = b.by_ := by have h' := congrArg State.by_ he; exact h'
  have hr : a.reason = b.reason := by have h' := congrArg State.reason he; exact h'
  obtain ⟨st1, sv1, n1, b1, r1, w1, k1⟩ := a
  obtain ⟨st2, sv2, n2, b2, r2, w2, k2⟩ := b
  simp only at hst hw hb hr hsv
  subst hst hw hb hr hsv
  cases st1 with
  | some x => simp [conclude]
  | none =>
    cases w1 with
    | some w => simp [conclude]
    | none => cases sv1 <;> simp [conclude, loaded, hc]

theorem final_agree {r : Rules} (hc : r.survivedNeedsLoad = true) {s t : State} (h : Agree s t) :
    final r s = final r t := by
  unfold final
  rw [(conclude_agree hc h).1]

/-- A state that differs from another at most in the count of tests and in a `served` flag that the other also holds. -/
def Below (s t : State) : Prop :=
  uncounted s = uncounted t ∧ (s.served = true → t.served = true)

theorem step_below {r : Rules} (hg : r.decidedGuard = true) {s t : State} (h : Below s t) (o : Observation) :
    Below (step r s o) (step r t o) := by
  refine ⟨?_, ?_⟩
  · rw [uncounted_step hg s, uncounted_step hg t, h.1]
  · intro hsv
    rw [step_served hg] at hsv ⊢
    rw [← status_eq_of_uncounted h.1]
    cases hs : s.served
    · rw [hs] at hsv
      simp only [Bool.false_or] at hsv
      simp [hsv]
    · simp [h.2 hs]

theorem foldl_below {r : Rules} (hg : r.decidedGuard = true) (os : List Observation) :
    ∀ s t, Below s t → Below (os.foldl (step r) s) (os.foldl (step r) t) := by
  induction os with
  | nil => intro s t h; exact h
  | cons o os ih => intro s t h; exact ih _ _ (step_below hg h o)

theorem final_below {r : Rules} (hc : r.survivedNeedsLoad = true) {s t : State} (h : Below s t) :
    final r s = final r t ∨ (final r s = .noCoverage ∧ final r t = .survived) := by
  obtain ⟨he, hsv⟩ := h
  have hst := status_eq_of_uncounted he
  have hw := waiting_eq_of_uncounted he
  obtain ⟨st1, sv1, n1, b1, r1, w1, k1⟩ := s
  obtain ⟨st2, sv2, n2, b2, r2, w2, k2⟩ := t
  simp only at hst hw hsv
  subst hst hw
  cases st1 with
  | some x => exact Or.inl rfl
  | none =>
    cases w1 with
    | some w => exact Or.inl rfl
    | none =>
      cases sv1 <;> cases sv2
      · left; simp [final, conclude, loaded, hc]
      · right; simp [final, conclude, loaded, hc]
      · simp at hsv
      · left; simp [final, conclude, loaded, hc]

/-! ## Tests that the selection skips -/

/-- A test that never loaded the mutant, passed, and reported nothing else.
`load_failed` and `syntax` stay free, since `Evidence::target` reports a target that a test never loaded as failed to load. -/
def isNeutral (o : Observation) : Bool :=
  decide (o.served = false ∧ o.result = .pass ∧ o.anomaly = none ∧ o.bypassed = false ∧
    o.invalidCall = none ∧ o.readCheck = none)

theorem classify_neutral {r : Rules} (hs : r.servedAfterLoad = true) {o : Observation}
    (h : isNeutral o = true) : classify r o = .unserved := by
  simp only [isNeutral, decide_eq_true_eq] at h
  obtain ⟨hsv, hr, ha, hb, hi, hc⟩ := h
  simp [classify, afterChecks, unservedEffect, hsv, hr, ha, hb, hi, hc, limit, hs]

theorem agree_step_neutral {r : Rules} (hg : r.decidedGuard = true) (hs : r.servedAfterLoad = true)
    (s : State) {o : Observation} (h : isNeutral o = true) : Agree (step r s o) s := by
  cases hst : s.status with
  | some st => rw [step_of_decided hg hst]; exact ⟨rfl, rfl⟩
  | none => rw [step_of_undecided r hst, classify_neutral hs h]; exact ⟨rfl, rfl⟩

theorem dropNeutral_agree {r : Rules} (hg : r.decidedGuard = true) (hs : r.servedAfterLoad = true)
    (os : List Observation) :
    ∀ s t, Agree s t →
      Agree (os.foldl (step r) s) ((os.filter (fun o => !isNeutral o)).foldl (step r) t) := by
  induction os with
  | nil => intro s t h; exact h
  | cons o os ih =>
    intro s t h
    by_cases hn : isNeutral o = true
    · rw [List.filter_cons_of_neg (by simp [hn]), List.foldl_cons]
      exact ih _ _ ((agree_step_neutral hg hs s hn).trans h)
    · rw [List.filter_cons_of_pos (by simpa using hn), List.foldl_cons, List.foldl_cons]
      exact ih _ _ (step_agree hg h o)

/-- Removing every neutral observation leaves the final status unchanged. -/
theorem neutralObservationsDecideNothing (r : Rules) (hg : r.decidedGuard = true)
    (hs : r.servedAfterLoad = true) (hc : r.survivedNeedsLoad = true) (os : List Observation) :
    final r (runAll r os) = final r (runAll r (os.filter (fun o => !isNeutral o))) :=
  final_agree hc (dropNeutral_agree hg hs os start start ⟨rfl, rfl⟩)

/-- One insertion of a neutral observation, with everything else that changes.
The status, the deciding test, the waiting value, the timeouts, and `served` stay the same.
The count of tests grows by one when the neutral observation arrives before a decision.
The concluded reason can change only for `NoCoverage`, from `unreached` to `not-loaded`. -/
theorem neutralInsertion (r : Rules) (hg : r.decidedGuard = true) (hs : r.servedAfterLoad = true)
    (hc : r.survivedNeedsLoad = true) (pre post : List Observation) (n : Observation)
    (hn : isNeutral n = true) :
    final r (runAll r (pre ++ n :: post)) = final r (runAll r (pre ++ post)) ∧
      uncounted (runAll r (pre ++ n :: post)) = uncounted (runAll r (pre ++ post)) ∧
      (runAll r (pre ++ n :: post)).served = (runAll r (pre ++ post)).served ∧
      (runAll r (pre ++ n :: post)).tests =
        (runAll r (pre ++ post)).tests + (if (runAll r pre).status = none then 1 else 0) ∧
      ((conclude r (runAll r (pre ++ n :: post))).status ≠ some .noCoverage →
        (conclude r (runAll r (pre ++ n :: post))).reason = (conclude r (runAll r (pre ++ post))).reason) := by
  simp only [runAll, List.foldl_append, List.foldl_cons]
  have ha : Agree (post.foldl (step r) (step r (pre.foldl (step r) start) n))
      (post.foldl (step r) (pre.foldl (step r) start)) :=
    foldl_agree hg post _ _ (agree_step_neutral hg hs _ hn)
  exact ⟨final_agree hc ha, ha.1, ha.2,
    foldl_shift hg post _ _ _ (agree_step_neutral hg hs _ hn) (step_tests hg _ _), (conclude_agree hc ha).2.2⟩

/-- Empirical premises about a test that the selection skips and that never loads the mutant. -/
structure NeverLoads (onMutant onOriginal : Observation) : Prop where
  /-- Complete trace: the test did not load the file in the baseline, and it still does not. -/
  notServed : onMutant.served = false
  /-- Locality: a test that never loads the mutant observes what it observed on the original. -/
  sameResult : onMutant.result = onOriginal.result
  sameAnomaly : onMutant.anomaly = onOriginal.anomaly
  /-- `_after_test` sets `bypassed` to 0. -/
  notBypassed : onMutant.bypassed = false
  /-- An unresolved introduced call needs a loaded target. -/
  noInvalidCall : onMutant.invalidCall = none
  /-- `_check_load` asks for a read check only after a failing test. -/
  noReadCheck : onMutant.readCheck = none

/-- The premise of a clean baseline for one test. -/
structure CleanBaseline (onOriginal : Observation) : Prop where
  passes : onOriginal.result = .pass
  /-- No anomaly, including none that `baseline_anomaly` would copy. -/
  noAnomaly : onOriginal.anomaly = none

theorem neverLoadsIsNeutral {onMutant onOriginal : Observation} (p : NeverLoads onMutant onOriginal)
    (c : CleanBaseline onOriginal) : isNeutral onMutant = true := by
  simp [isNeutral, p.notServed, p.sameResult, c.passes, p.sameAnomaly, c.noAnomaly, p.notBypassed,
    p.noInvalidCall, p.noReadCheck]

/-- Running a test that never loads the mutant changes no status. -/
theorem skippingATestThatNeverLoads (r : Rules) (hg : r.decidedGuard = true) (hs : r.servedAfterLoad = true)
    (hc : r.survivedNeedsLoad = true) (pre post : List Observation) (onMutant onOriginal : Observation)
    (p : NeverLoads onMutant onOriginal) (c : CleanBaseline onOriginal) :
    final r (runAll r (pre ++ onMutant :: post)) = final r (runAll r (pre ++ post)) :=
  (neutralInsertion r hg hs hc pre post onMutant (neverLoadsIsNeutral p c)).1

/-- Empirical premises about a test that loads the file but never reaches the mutated statement,
which line-mode `tests_for` in `Coverage.pm` also skips. -/
structure LoadsButNeverReaches (onMutant : Observation) : Prop where
  served : onMutant.served = true
  /-- The mutant compiles. -/
  loads : onMutant.loadFailed = false
  /-- Complete line trace, locality, and a clean baseline. -/
  passes : onMutant.result = .pass
  noAnomaly : onMutant.anomaly = none
  notBypassed : onMutant.bypassed = false
  noInvalidCall : onMutant.invalidCall = none
  noReadCheck : onMutant.readCheck = none

theorem loadsButNeverReaches_classify (r : Rules) {o : Observation} (p : LoadsButNeverReaches o) :
    classify r o = .servedPass := by
  simp [classify, afterChecks, p.served, p.loads, p.passes, p.noAnomaly, p.notBypassed, p.noInvalidCall,
    p.noReadCheck, limit]

theorem below_step_servedPass {r : Rules} (hg : r.decidedGuard = true) (s : State) {o : Observation}
    (h : classify r o = .servedPass) : Below s (step r s o) := by
  cases hs : s.status with
  | some st => rw [step_of_decided hg hs]; exact ⟨rfl, id⟩
  | none => rw [step_of_undecided r hs, h]; exact ⟨rfl, fun _ => rfl⟩

/-- A test that loads the mutant and passes changes the status at most from `NoCoverage` to `Survived`,
so the side of the score stays the same. -/
theorem skippingATestThatNeverReaches (r : Rules) (hg : r.decidedGuard = true)
    (hc : r.survivedNeedsLoad = true) (pre post : List Observation) (o : Observation)
    (p : LoadsButNeverReaches o) :
    (final r (runAll r (pre ++ o :: post)) = final r (runAll r (pre ++ post)) ∨
        (final r (runAll r (pre ++ post)) = .noCoverage ∧ final r (runAll r (pre ++ o :: post)) = .survived)) ∧
      (final r (runAll r (pre ++ o :: post))).role = (final r (runAll r (pre ++ post))).role := by
  simp only [runAll, List.foldl_append, List.foldl_cons]
  have hb : Below (post.foldl (step r) (pre.foldl (step r) start))
      (post.foldl (step r) (step r (pre.foldl (step r) start) o)) :=
    foldl_below hg post _ _ (below_step_servedPass hg _ (loadsButNeverReaches_classify r p))
  rcases final_below hc hb with h | ⟨h₁, h₂⟩
  · exact ⟨Or.inl h.symm, by rw [h]⟩
  · exact ⟨Or.inr ⟨h₁, h₂⟩, by rw [h₁, h₂]; rfl⟩

/-! ## The budget of timeouts -/

/-- An observation that reaches the limit branch of `step`. -/
def countsAsTimeout (r : Rules) (o : Observation) : Bool :=
  (classify r o).isLimit

/-- At most the budget of timeouts, and fewer while undecided. -/
def Budget (r : Rules) (s : State) : Prop :=
  s.timeouts ≤ r.timeoutsTried ∧ (s.status = none → s.timeouts < r.timeoutsTried)

theorem waits_eq {r : Rules} (hstep : r.timeoutStep = 1) (hw : r.waitsBelowBudget = true) (n : Nat) :
    waits r (n + r.timeoutStep) = decide (n + 1 < r.timeoutsTried) := by
  simp [waits, hw, hstep]

theorem applyEffect_budget {r : Rules} (hstep : r.timeoutStep = 1) (hw : r.waitsBelowBudget = true)
    (n : State) (hs : n.status = none) (hb : n.timeouts < r.timeoutsTried) (t : TestId) (e : Effect) :
    Budget r (applyEffect r n t e) := by
  cases e with
  | decided d rs b => exact ⟨Nat.le_of_lt hb, fun h => by simp [applyEffect, decideAs] at h⟩
  | conflict rs => exact ⟨Nat.le_of_lt hb, fun _ => hb⟩
  | limit sv l =>
    simp only [applyEffect]
    rw [timedOut_eq r n hs, waits_eq hstep hw, hstep]
    by_cases hc : n.timeouts + 1 < r.timeoutsTried
    · simp only [hc, decide_true, ↓reduceIte]
      exact ⟨Nat.le_of_lt hc, fun _ => hc⟩
    · simp only [hc, decide_false, Bool.false_eq_true, ↓reduceIte]
      refine ⟨?_, fun h => by simp at h⟩
      show n.timeouts + 1 ≤ r.timeoutsTried
      omega
  | unserved => exact ⟨Nat.le_of_lt hb, fun _ => hb⟩
  | servedPass => exact ⟨Nat.le_of_lt hb, fun _ => hb⟩

theorem step_budget {r : Rules} (hg : r.decidedGuard = true) (hstep : r.timeoutStep = 1)
    (hw : r.waitsBelowBudget = true) {s : State} (h : Budget r s) (o : Observation) :
    Budget r (step r s o) := by
  cases hs : s.status with
  | some st => rw [step_of_decided hg hs]; exact h
  | none =>
    rw [step_of_undecided r hs]
    exact applyEffect_budget hstep hw { s with tests := s.tests + 1 } hs (h.2 hs) o.test (classify r o)

theorem foldl_budget {r : Rules} (hg : r.decidedGuard = true) (hstep : r.timeoutStep = 1)
    (hw : r.waitsBelowBudget = true) (os : List Observation) :
    ∀ s, Budget r s → Budget r (os.foldl (step r) s) := by
  induction os with
  | nil => intro s h; exact h
  | cons o os ih => intro s h; exact ih _ (step_budget hg hstep hw h o)

theorem applyEffect_timeouts {r : Rules} (hstep : r.timeoutStep = 1) (n : State) (hs : n.status = none)
    (t : TestId) (e : Effect) :
    (applyEffect r n t e).timeouts = n.timeouts + (if e.isLimit then 1 else 0) := by
  cases e with
  | limit sv l =>
    simp only [applyEffect]
    rw [timedOut_eq r n hs, hstep]
    split <;> rfl
  | decided d rs b => rfl
  | conflict rs => rfl
  | unserved => rfl
  | servedPass => rfl

theorem step_timeouts {r : Rules} (hstep : r.timeoutStep = 1) {s : State} (hs : s.status = none)
    (o : Observation) : (step r s o).timeouts = s.timeouts + (if countsAsTimeout r o then 1 else 0) := by
  rw [step_of_undecided r hs]
  exact applyEffect_timeouts hstep { s with tests := s.tests + 1 } hs o.test (classify r o)

theorem foldl_timeouts {r : Rules} (hg : r.decidedGuard = true) (hstep : r.timeoutStep = 1)
    (os : List Observation) :
    ∀ s : State, (os.foldl (step r) s).status = none →
      (os.foldl (step r) s).timeouts = s.timeouts + os.countP (countsAsTimeout r) := by
  induction os with
  | nil => intro s _; simp
  | cons o os ih =>
    intro s h
    rw [List.foldl_cons] at h ⊢
    have hs1 : (step r s o).status = none := by
      cases h1 : (step r s o).status with
      | none => rfl
      | some st => rw [foldl_of_decided hg h1, h1] at h; cases h
    have hs0 : s.status = none := by
      cases h0 : s.status with
      | none => rfl
      | some st => rw [step_of_decided hg h0, h0] at hs1; cases hs1
    rw [ih _ h, step_timeouts hstep hs0, List.countP_cons]
    by_cases hc : countsAsTimeout r o = true <;> simp [hc] <;> omega

/-- The timeouts never exceed a positive budget, a state at the budget is decided,
and a sequence with the budget of counted timeouts ends decided. -/
theorem timeoutBudget (r : Rules) (hg : r.decidedGuard = true) (hstep : r.timeoutStep = 1)
    (hw : r.waitsBelowBudget = true) (hpos : 0 < r.timeoutsTried) (os : List Observation) :
    (runAll r os).timeouts ≤ r.timeoutsTried ∧
      ((runAll r os).timeouts = r.timeoutsTried → (runAll r os).status ≠ none) ∧
      (r.timeoutsTried ≤ os.countP (countsAsTimeout r) → (runAll r os).status ≠ none) := by
  simp only [runAll]
  have hb : Budget r (os.foldl (step r) start) :=
    foldl_budget hg hstep hw os start ⟨Nat.zero_le _, fun _ => hpos⟩
  refine ⟨hb.1, fun he hn => ?_, fun hc hn => ?_⟩
  · have := hb.2 hn
    omega
  · have h1 := foldl_timeouts hg hstep os start hn
    have h2 := hb.2 hn
    have h0 : start.timeouts = 0 := rfl
    omega

/-! ## Decided statuses -/

def WaitingOk (w : Waiting) : Prop :=
  w.status = .noVerdict ∨ w.status = .timeout

/-- A decided status is never on the undetected side, and a waiting value is `NoVerdict` or `Timeout`. -/
def Good (s : State) : Prop :=
  (∀ st, s.status = some st → st.role ≠ .undetected) ∧ (∀ w, s.waiting = some w → WaitingOk w)

theorem good_start : Good start := by
  simp [Good, start]

theorem timeoutResult_ok (t : TestId) (sv : Bool) (l : Limit) : WaitingOk (timeoutResult t sv l) := by
  cases sv <;> simp [timeoutResult, WaitingOk]

theorem keepWaiting_ok (r : Rules) (cur : Option Waiting) (res : Waiting) (sv : Bool)
    (hc : ∀ w, cur = some w → WaitingOk w) (hr : WaitingOk res) : WaitingOk (keepWaiting r cur res sv) := by
  cases cur with
  | none => exact hr
  | some w =>
    simp only [keepWaiting]
    split
    · exact hr
    · exact hc w rfl

theorem applyEffect_good (r : Rules) {n : State} (hn : Good n) (hs : n.status = none) (t : TestId)
    (e : Effect) : Good (applyEffect r n t e) := by
  cases e with
  | decided d rs b =>
    refine ⟨fun st h => ?_, fun w h => ?_⟩
    · simp only [applyEffect, decideAs, Option.some.injEq] at h
      subst h
      cases d <;> simp [Decision.status, Status.role]
    · simp [applyEffect, decideAs] at h
  | conflict rs =>
    refine ⟨fun st h => ?_, fun w h => ?_⟩
    · simp [applyEffect, hs] at h
    · simp only [applyEffect, Option.some.injEq] at h
      subst h
      simp [WaitingOk]
  | limit sv l =>
    have hW := keepWaiting_ok r n.waiting (timeoutResult t sv l) sv hn.2 (timeoutResult_ok t sv l)
    simp only [applyEffect]
    rw [timedOut_eq r n hs]
    split
    · refine ⟨fun st h => ?_, fun w h => ?_⟩
      · simp [hs] at h
      · simp only [Option.some.injEq] at h
        subst h
        exact hW
    · refine ⟨fun st h => ?_, fun w h => ?_⟩
      · simp only [Option.some.injEq] at h
        subst h
        rcases hW with h1 | h1 <;> simp [h1, Status.role]
      · simp at h
  | unserved => exact hn
  | servedPass => exact ⟨fun st h => hn.1 st h, fun w h => hn.2 w h⟩

theorem step_good {r : Rules} (hg : r.decidedGuard = true) {s : State} (h : Good s) (o : Observation) :
    Good (step r s o) := by
  cases hs : s.status with
  | some st => rw [step_of_decided hg hs]; exact h
  | none =>
    rw [step_of_undecided r hs]
    exact applyEffect_good r (n := { s with tests := s.tests + 1 }) h hs o.test (classify r o)

theorem foldl_good {r : Rules} (hg : r.decidedGuard = true) (os : List Observation) :
    ∀ s, Good s → Good (os.foldl (step r) s) := by
  induction os with
  | nil => intro s h; exact h
  | cons o os ih => intro s h; exact ih _ (step_good hg h o)

/-- `step` never decides `Survived` or `NoCoverage`; only `conclude` gives them. -/
theorem stepNeverDecidesUndetected (r : Rules) (hg : r.decidedGuard = true) (os : List Observation)
    (st : Status) (h : (runAll r os).status = some st) : st.role ≠ .undetected :=
  (foldl_good hg os start good_start).1 st h

theorem status_of_final_killed (r : Rules) {s : State} (hg : Good s) (h : final r s = .killed) :
    s.status = some .killed := by
  obtain ⟨st, sv, n, b, rs, w, k⟩ := s
  cases st with
  | some x =>
    simp only [final, conclude] at h
    subst h
    rfl
  | none =>
    exfalso
    cases w with
    | some w =>
      simp only [final, conclude] at h
      rcases hg.2 w rfl with h1 | h1 <;> rw [h1] at h <;> cases h
    | none =>
      cases hl : loaded r ⟨none, sv, n, b, rs, none, k⟩ <;> simp [final, conclude, hl] at h

theorem applyEffect_killed (r : Rules) {n : State} (hn : Good n) (hs : n.status = none) (t : TestId)
    (e : Effect) : (applyEffect r n t e).status = some .killed ↔ ∃ rs b, e = .decided .killed rs b := by
  constructor
  · intro h
    cases e with
    | decided d rs b =>
      cases d with
      | killed => exact ⟨rs, b, rfl⟩
      | compileError => simp [applyEffect, decideAs, Decision.status] at h
      | noVerdict => simp [applyEffect, decideAs, Decision.status] at h
    | conflict rs => simp [applyEffect, hs] at h
    | limit sv l =>
      have hW := keepWaiting_ok r n.waiting (timeoutResult t sv l) sv hn.2 (timeoutResult_ok t sv l)
      simp only [applyEffect] at h
      rw [timedOut_eq r n hs] at h
      split at h
      · simp [hs] at h
      · simp only [Option.some.injEq] at h
        rcases hW with h1 | h1 <;> rw [h1] at h <;> cases h
    | unserved => simp [applyEffect, hs] at h
    | servedPass => simp [applyEffect, hs] at h
  · rintro ⟨rs, b, rfl⟩
    rfl

theorem step_killed_iff (r : Rules) {s : State} (h : Good s) (hs : s.status = none) (o : Observation) :
    (step r s o).status = some .killed ↔ ∃ rs b, classify r o = .decided .killed rs b := by
  rw [step_of_undecided r hs]
  exact applyEffect_killed r (n := { s with tests := s.tests + 1 }) h hs o.test (classify r o)

/-- An observation that kills from the start kills from every undecided state. -/
theorem killedFromStart (r : Rules) {o : Observation} (h : (step r start o).status = some .killed)
    {s : State} (hg : Good s) (hs : s.status = none) : (step r s o).status = some .killed :=
  (step_killed_iff r hg hs o).2 ((step_killed_iff r good_start rfl o).1 h)

/-! ## Stopping a test at its first reported failure -/

namespace Tap

/-- The phases of a stream, `@PHASES` in `Tap.pm`. -/
inductive Phase where
  | start
  | versioned
  | planned
  | unplanned
  | closed
  | failed
  deriving DecidableEq, Repr

/-- The position of a phase in `@PHASES`. -/
def Phase.index : Phase → Nat
  | .start => 0
  | .versioned => 1
  | .planned => 2
  | .unplanned => 3
  | .closed => 4
  | .failed => 5

/-- The kinds of line, one for each row of `@KINDS` in `Tap.pm`. -/
inductive Kind where
  | test
  | comment
  | plan
  | version
  | bailOut
  | blockStart
  | pragma
  | unknown
  deriving DecidableEq, Repr

def kinds : List Kind :=
  [.test, .comment, .plan, .version, .bailOut, .blockStart, .pragma, .unknown]

/-- The table of the reader that `VerdictRules` reads from `Tap.pm`:
the next phases of each row of `@KINDS` in the order of `@PHASES`, and `$HELD_BYTES`. -/
structure Table where
  rows : Kind → List Phase
  heldBytes : Nat

/-- The rows of `@KINDS` in the source when the model was written.
`Verdict.productionVerdictRulesAreSourceBound` checks the generated rows against them. -/
def sourceRows : Kind → List Phase
  | .test => [.unplanned, .unplanned, .planned, .unplanned, .failed, .failed]
  | .comment => [.start, .versioned, .planned, .unplanned, .closed, .failed]
  | .plan => [.planned, .planned, .failed, .closed, .failed, .failed]
  | .version => [.versioned, .failed, .failed, .failed, .failed, .failed]
  | .bailOut => [.start, .versioned, .planned, .unplanned, .closed, .failed]
  | .blockStart => [.start, .versioned, .planned, .unplanned, .closed, .failed]
  | .pragma => [.start, .versioned, .planned, .unplanned, .closed, .failed]
  | .unknown => [.start, .versioned, .planned, .unplanned, .closed, .failed]

/-- `%follows` of a row. -/
def follows (t : Table) (k : Kind) (p : Phase) : Phase :=
  (t.rows k).getD p.index .failed

/-- Every row keeps a failed stream failed. -/
def failedStays (t : Table) : Bool :=
  kinds.all (fun k => follows t k .failed == .failed)

theorem follows_failed {t : Table} (hf : failedStays t = true) (k : Kind) : follows t k .failed = .failed := by
  simp only [failedStays, kinds, List.all_cons, List.all_nil, Bool.and_true, Bool.and_eq_true,
    beq_iff_eq] at hf
  obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8⟩ := hf
  cases k
  · exact h1
  · exact h2
  · exact h3
  · exact h4
  · exact h5
  · exact h6
  · exact h7
  · exact h8

/-- The grammar that `%READS` selects. -/
inductive Grammar where
  | v12
  | v13
  deriving DecidableEq, Repr

/-- A line as the first matching row of `%ROWS` classifies it, with the captures that the action of the row reads. -/
inductive Line where
  | test (negated : Bool) (number : Option Nat) (todo : Bool)
  | comment
  | plan (count : Nat) (todo : List Nat)
  | version (number : Nat)
  | bailOut
  | blockStart (width chars : Nat)
  | pragma (strict ignoreExit : Option Bool)
  | unknown

def Line.kind : Line → Kind
  | .test _ _ _ => .test
  | .comment => .comment
  | .plan _ _ => .plan
  | .version _ => .version
  | .bailOut => .bailOut
  | .blockStart _ _ => .blockStart
  | .pragma _ _ => .pragma
  | .unknown => .unknown

/-- One complete line of output, with the facts that the patterns of `Tap.pm` decide about it.
The model takes these facts as given instead of running the regular expressions. -/
structure RawLine where
  /-- `length $bytes`. -/
  bytes : Nat
  /-- The decoder of the grammar returns a line, given whether a block is open. -/
  decodes : Grammar → Bool → Bool
  /-- The first row of `%ROWS` of the grammar that matches the decoded line. -/
  line : Grammar → Line
  /-- The length of the leading whitespace of the decoded line. -/
  pad : Nat
  /-- After the given width, the line matches `$BLOCK_END`. -/
  endsBlock : Nat → Bool

/-- An open YAML block. -/
structure Block where
  width : Nat
  bytes : Nat
  lines : List RawLine

/-- `$STATE` of `Tap.pm` at whole lines, without `rest`. -/
structure Reader where
  grammar : Grammar
  phase : Phase
  planned : Option Nat
  seen : Nat
  todo : List Nat
  strict : Bool
  ignoreExit : Bool
  bailed : Bool
  blank : Bool
  block : Option Block
  overlong : Bool

/-- `start` of `Tap.pm`. -/
def initial : Reader :=
  { grammar := .v12, phase := .start, planned := none, seen := 0, todo := [], strict := false,
    ignoreExit := false, bailed := false, blank := false, block := none, overlong := false }

/-- `_test` after the table moved the phase. -/
def testLine (w : Reader) (negated : Bool) (number : Option Nat) (todo : Bool) : Reader :=
  let count := w.seen + 1
  let listed : Bool := match number with
    | some n => w.todo.contains n
    | none => false
  let remaining : List Nat := match number with
    | some n => w.todo.filter (fun m => m != n)
    | none => w.todo
  let beyond : Bool := match w.planned with
    | some p => decide (count > p)
    | none => false
  let astray : Bool := match number with
    | some n => n != count
    | none => false
  let broken : Bool := negated && !todo && !listed
  { w with seen := count, todo := remaining,
           phase := if beyond || astray || broken then .failed else w.phase }

/-- The actions of the rows. -/
def act (w : Reader) (raw : RawLine) : Line → Reader
  | .test negated number todo => testLine w negated number todo
  | .comment => w
  | .plan count todo => { w with planned := some count, todo := todo }
  | .version number =>
    if number = 13 ∨ number = 14 then { w with grammar := .v13 } else { w with phase := .failed }
  | .bailOut => { w with bailed := true }
  | .blockStart width chars => { w with block := some ⟨width, chars, [raw]⟩ }
  | .pragma strict ignoreExit =>
    { w with strict := strict.getD w.strict, ignoreExit := ignoreExit.getD w.ignoreExit }
  | .unknown => if w.strict then { w with phase := .failed } else w

/-- `_continue_block`, with `_is_document` as an oracle. -/
def continueBlock (t : Table) (isDocument : List RawLine → Bool) (w : Reader) (b : Block) (raw : RawLine) :
    Reader :=
  let w := { w with block := none }
  if raw.pad < b.width then { w with phase := .failed }
  else if b.bytes + raw.bytes > t.heldBytes then { w with overlong := true }
  else
    let b := { b with bytes := b.bytes + raw.bytes, lines := b.lines ++ [raw] }
    if raw.endsBlock b.width = false then { w with block := some b }
    else if isDocument b.lines = false then { w with phase := .failed }
    else w

/-- `_read`. -/
def readLine (t : Table) (isDocument : List RawLine → Bool) (w : Reader) (raw : RawLine) : Reader :=
  if raw.decodes w.grammar w.block.isSome = false then { w with phase := .failed }
  else
    match w.block with
    | some b => continueBlock t isDocument w b raw
    | none =>
      act { w with phase := follows t (raw.line w.grammar).kind w.phase } raw (raw.line w.grammar)

/-- The empty line that `_take` reads before a line after a blank.
It decodes, matches only `$ANY_LINE`, and has no leading whitespace. -/
def emptyLine : RawLine :=
  { bytes := 0, decodes := fun _ _ => true, line := fun _ => .unknown, pad := 0,
    endsBlock := fun _ => false }

/-- `_take`, with the block that `_bounded` drops at the end of the piece. -/
def takeLine (t : Table) (isDocument : List RawLine → Bool) (w : Reader) (raw : RawLine) : Reader :=
  if raw.bytes > t.heldBytes then { w with overlong := true, block := none }
  else if raw.bytes ≠ 0 then
    readLine t isDocument
      { (if w.blank then readLine t isDocument w emptyLine else w) with blank := false } raw
  else { w with blank := true }

/-- `feed` at whole lines: an overlong stream reads no more lines. -/
def takeLines (t : Table) (isDocument : List RawLine → Bool) : Reader → List RawLine → Reader
  | w, [] => w
  | w, raw :: rest => if w.overlong then w else takeLines t isDocument (takeLine t isDocument w raw) rest

/-- The end of `finish`. -/
def closeStream (w : Reader) : Reader :=
  if w.block.isSome then { w with blank := false, phase := .failed } else { w with blank := false }

/-- `finish`; an overlong stream holds no unfinished line. -/
def finishStream (t : Table) (isDocument : List RawLine → Bool) (w : Reader) (rest : RawLine) : Reader :=
  closeStream (if w.overlong then w else takeLine t isDocument w rest)

/-- `failed_already`. -/
def failedAlready (w : Reader) : Bool :=
  w.phase == .failed || w.bailed

/-- `passed`. -/
def passed (t : Table) (isDocument : List RawLine → Bool) (w : Reader) (rest : RawLine) (status : Nat) : Bool :=
  let e := finishStream t isDocument w rest
  if failedAlready e || e.overlong then false
  else if status != 0 && !e.ignoreExit then false
  else
    match e.planned with
    | some p => e.seen == p
    | none => false

def Failed (w : Reader) : Prop :=
  w.phase = .failed ∨ w.bailed = true

theorem failedAlready_iff (w : Reader) : failedAlready w = true ↔ Failed w := by
  simp [failedAlready, Failed]

theorem act_failed (w : Reader) (raw : RawLine) (l : Line) (h : Failed w) : Failed (act w raw l) := by
  rcases h with h | h
  · cases l with
    | test negated number todo => left; simp [act, testLine, h]
    | comment => exact Or.inl h
    | plan count todo => exact Or.inl h
    | version number =>
      simp only [act]
      split
      · exact Or.inl h
      · exact Or.inl rfl
    | bailOut => exact Or.inl h
    | blockStart width chars => exact Or.inl h
    | pragma strict ignoreExit => exact Or.inl h
    | unknown =>
      simp only [act]
      split
      · exact Or.inl rfl
      · exact Or.inl h
  · cases l with
    | test negated number todo => exact Or.inr h
    | comment => exact Or.inr h
    | plan count todo => exact Or.inr h
    | version number =>
      simp only [act]
      split
      · exact Or.inr h
      · exact Or.inr h
    | bailOut => exact Or.inr rfl
    | blockStart width chars => exact Or.inr h
    | pragma strict ignoreExit => exact Or.inr h
    | unknown =>
      simp only [act]
      split
      · exact Or.inr h
      · exact Or.inr h

theorem continueBlock_failed (t : Table) (isDocument : List RawLine → Bool) (w : Reader) (b : Block)
    (raw : RawLine) (h : Failed w) : Failed (continueBlock t isDocument w b raw) := by
  simp only [continueBlock]
  split
  · exact Or.inl rfl
  · split
    · exact h
    · split
      · exact h
      · split
        · exact Or.inl rfl
        · exact h

theorem readLine_failed {t : Table} (hf : failedStays t = true) (isDocument : List RawLine → Bool) (w : Reader)
    (raw : RawLine) (h : Failed w) : Failed (readLine t isDocument w raw) := by
  unfold readLine
  split
  · exact Or.inl rfl
  · split
    · exact continueBlock_failed t isDocument w _ raw h
    · apply act_failed
      rcases h with h | h
      · left
        show follows t _ w.phase = .failed
        rw [h, follows_failed hf]
      · exact Or.inr h

theorem takeLine_failed {t : Table} (hf : failedStays t = true) (isDocument : List RawLine → Bool) (w : Reader)
    (raw : RawLine) (h : Failed w) : Failed (takeLine t isDocument w raw) := by
  unfold takeLine
  split
  · exact h
  · split
    · apply readLine_failed hf
      have hx : Failed (if w.blank then readLine t isDocument w emptyLine else w) := by
        split
        · exact readLine_failed hf isDocument w emptyLine h
        · exact h
      exact hx
    · exact h

theorem takeLines_failed {t : Table} (hf : failedStays t = true) (isDocument : List RawLine → Bool)
    (xs : List RawLine) : ∀ w, Failed w → Failed (takeLines t isDocument w xs) := by
  induction xs with
  | nil => intro w h; exact h
  | cons x xs ih =>
    intro w h
    simp only [takeLines]
    split
    · exact h
    · exact ih _ (takeLine_failed hf isDocument w x h)

theorem takeLines_overlong (t : Table) (isDocument : List RawLine → Bool) (w : Reader) (h : w.overlong = true)
    (ys : List RawLine) : takeLines t isDocument w ys = w := by
  cases ys with
  | nil => rfl
  | cons y ys => simp [takeLines, h]

theorem takeLines_append (t : Table) (isDocument : List RawLine → Bool) (xs ys : List RawLine) :
    ∀ w, takeLines t isDocument w (xs ++ ys) = takeLines t isDocument (takeLines t isDocument w xs) ys := by
  induction xs with
  | nil => intro w; rfl
  | cons x xs ih =>
    intro w
    by_cases h : w.overlong = true
    · simp [takeLines, h, takeLines_overlong t isDocument w h]
    · simp [takeLines, h, ih]

theorem closeStream_failed (w : Reader) (h : Failed w) : Failed (closeStream w) := by
  unfold closeStream
  split
  · exact Or.inl rfl
  · exact h

theorem finishStream_failed {t : Table} (hf : failedStays t = true) (isDocument : List RawLine → Bool)
    (w : Reader) (rest : RawLine) (h : Failed w) : Failed (finishStream t isDocument w rest) := by
  have h1 : Failed (if w.overlong then w else takeLine t isDocument w rest) := by
    split
    · exact h
    · exact takeLine_failed hf isDocument w rest h
  unfold finishStream
  exact closeStream_failed _ h1

theorem passed_of_failed {t : Table} (hf : failedStays t = true) (isDocument : List RawLine → Bool)
    (w : Reader) (rest : RawLine) (status : Nat) (h : Failed w) : passed t isDocument w rest status = false := by
  have hfa : failedAlready (finishStream t isDocument w rest) = true :=
    (failedAlready_iff _).2 (finishStream_failed hf isDocument w rest h)
  simp [passed, hfa]

/-- The flag of `failed_already` is monotone in the stream. -/
theorem failedStaysFailed {t : Table} (hf : failedStays t = true) (isDocument : List RawLine → Bool)
    (w : Reader) (xs zs : List RawLine) (h : failedAlready (takeLines t isDocument w xs) = true) :
    failedAlready (takeLines t isDocument w (xs ++ zs)) = true := by
  rw [takeLines_append]
  exact (failedAlready_iff _).2 (takeLines_failed hf isDocument zs _ ((failedAlready_iff _).1 h))

/-- Once `failed_already` holds after the lines `xs`, every continuation fails:
the lines that the pool still reads after it asks a stopped test to end,
and every line that the test would have printed had it run to its end. -/
theorem stopOnFailureKeepsTheVerdict {t : Table} (hf : failedStays t = true) (isDocument : List RawLine → Bool)
    (w : Reader) (xs : List RawLine) (h : failedAlready (takeLines t isDocument w xs) = true)
    (zs : List RawLine) (rest : RawLine) (status : Nat) :
    passed t isDocument (takeLines t isDocument w (xs ++ zs)) rest status = false :=
  passed_of_failed hf isDocument _ rest status
    ((failedAlready_iff _).1 (failedStaysFailed hf isDocument w xs zs h))

/-- The causes that end a test in the pool. -/
inductive Cause where
  | stopped
  | timedOut
  | overflowed
  deriving DecidableEq, Repr

/-- `_supervise` in `Pool.pm`: the first cause that holds in a turn.
`stopFirst` holds when the reported failure comes first; its negation checks the deadline first. -/
def firstCause (stopFirst stopOnFailure failed deadlinePassed overflowed : Bool) : Option Cause :=
  if stopFirst then
    if stopOnFailure && failed then some .stopped
    else if deadlinePassed then some .timedOut
    else if overflowed then some .overflowed
    else none
  else
    if deadlinePassed then some .timedOut
    else if stopOnFailure && failed then some .stopped
    else if overflowed then some .overflowed
    else none

/-- `_result` in `Pool.pm` and `_ending` in `Runner.pm` for a test that one cause ended. -/
def ending (cause : Option Cause) (overlong tapPassed : Bool) : Result :=
  let timedOut := decide (cause = some .timedOut)
  let stopped := decide (cause = some .stopped)
  let overflowed := decide (cause = some .overflowed) || (overlong && !stopped && !timedOut)
  let passed := !(timedOut || overflowed) && tapPassed
  if timedOut then .timeout else if overflowed then .overflow else if passed then .pass else .fail

/-- A reported failure ends a stopping test even in the turn that also reaches a limit. -/
theorem stopWinsTheTurn {stopFirst : Bool} (hs : stopFirst = true) (deadlinePassed overflowed : Bool) :
    firstCause stopFirst true true deadlinePassed overflowed = some .stopped := by
  simp [firstCause, hs]

/-- A test that the pool stopped at a reported failure gives `fail`,
and the same test run to its end gives `fail`, `timeout`, or `overflow`, never `pass`. -/
theorem stopOnFailureResult {t : Table} (hf : failedStays t = true) {stopFirst : Bool} (hs : stopFirst = true)
    (isDocument : List RawLine → Bool) (w : Reader) (xs : List RawLine)
    (h : failedAlready (takeLines t isDocument w xs) = true) (drained rest : List RawLine) (last last' : RawLine)
    (status status' : Nat) (deadlinePassed overflowed overlong overlong' : Bool) (cause : Option Cause) :
    ending (firstCause stopFirst true true deadlinePassed overflowed) overlong
        (passed t isDocument (takeLines t isDocument w (xs ++ drained)) last status) = .fail ∧
      ending cause overlong' (passed t isDocument (takeLines t isDocument w (xs ++ rest)) last' status') ≠
        .pass := by
  rw [stopOnFailureKeepsTheVerdict hf isDocument w xs h drained last status,
    stopOnFailureKeepsTheVerdict hf isDocument w xs h rest last' status', stopWinsTheTurn hs]
  constructor
  · cases overlong <;> decide
  · cases overlong' <;> cases cause with
    | none => decide
    | some c => cases c <;> decide

/-- A line that every grammar decodes and classifies as `l`. -/
def lineOf (l : Line) : RawLine :=
  { bytes := 1, decodes := fun _ _ => true, line := fun _ => l, pad := 0, endsBlock := fun _ => false }

end Tap

/-! ## Mutants with equal compiled code -/

theorem map_eq_of_forall {f g : TestId → Observation} :
    ∀ l : List TestId, (∀ t ∈ l, f t = g t) → l.map f = l.map g
  | [], _ => rfl
  | t :: ts, h => by
    simp only [List.map_cons]
    rw [h t (by simp), map_eq_of_forall ts (fun x hx => h x (by simp [hx]))]

/-- Two mutants whose selected tests observe the same thing get the same state.
`sameCode` is the premise that equal compiled code and determinism give equal observations,
and the shared list `tests` is the premise that both mutants select the same tests in the same order. -/
theorem sameObservationsSameVerdict (r : Rules) (tests : List TestId) (observe₁ observe₂ : TestId → Observation)
    (sameCode : ∀ t ∈ tests, observe₁ t = observe₂ t) :
    runAll r (tests.map observe₁) = runAll r (tests.map observe₂) ∧
      final r (runAll r (tests.map observe₁)) = final r (runAll r (tests.map observe₂)) := by
  rw [map_eq_of_forall tests sameCode]
  exact ⟨rfl, rfl⟩

/-- A key of `%first` in `conclude_inventory`: the path of the source file and the compiled digest. -/
abbrev Key := Nat × Nat

/-- An entry of the inventory after `_observed_verdict`, with the fields that `conclude_inventory` reads. -/
structure Entry where
  path : Nat
  digest : Option Nat
  status : Status
  deriving DecidableEq, Repr

/-- The entries that join a group in `conclude_inventory`:
with `undetectedOnly`, only an undetected entry with a compiled digest; without it, every entry with a digest. -/
def Entry.key (undetectedOnly : Bool) (e : Entry) : Option Key :=
  match e.digest with
  | some d => if undetectedOnly = false ∨ e.status.role = .undetected then some (e.path, d) else none
  | none => none

def remember (k : Key) (seen : Key → Bool) : Key → Bool :=
  fun k' => decide (k' = k) || seen k'

/-- One entry of the loop of `conclude_inventory`. -/
def keepFirst (undetectedOnly : Bool) (seen : Key → Bool) (e : Entry) : Status × (Key → Bool) :=
  match e.key undetectedOnly with
  | some k => if seen k = true then (.ignored, seen) else (e.status, remember k seen)
  | none => (e.status, seen)

/-- The statuses that `conclude_inventory` gives in inventory order. -/
def dedup (undetectedOnly : Bool) (seen : Key → Bool) : List Entry → List Status
  | [] => []
  | e :: es => (keepFirst undetectedOnly seen e).1 :: dedup undetectedOnly (keepFirst undetectedOnly seen e).2 es

def countRole (r : Role) : List Status → Nat
  | [] => 0
  | s :: l => (if s.role = r then 1 else 0) + countRole r l

/-- The two sides of the score in `Score.pm`. -/
def scoreSides (l : List Status) : Nat × Nat :=
  (countRole .detected l, countRole .undetected l)

theorem key_role {u : Bool} (hu : u = true) {e : Entry} {k : Key} (h : e.key u = some k) :
    e.status.role = .undetected := by
  subst hu
  unfold Entry.key at h
  split at h
  · split at h
    · next hc => simpa using hc
    · cases h
  · cases h

theorem remember_comm (a b : Key) (s : Key → Bool) :
    remember a (remember b s) = remember b (remember a s) := by
  funext k
  simp only [remember]
  by_cases ha : k = a <;> by_cases hb : k = b <;> simp [ha, hb]

theorem remember_other {a k : Key} (s : Key → Bool) (h : k ≠ a) : remember a s k = s k := by
  simp [remember, h]

theorem keepFirst_swap {u : Bool} (hu : u = true) (seen : Key → Bool) (x y : Entry) (r : Role) :
    (keepFirst u (keepFirst u seen y).2 x).2 = (keepFirst u (keepFirst u seen x).2 y).2 ∧
      countRole r [(keepFirst u seen y).1, (keepFirst u (keepFirst u seen y).2 x).1] =
        countRole r [(keepFirst u seen x).1, (keepFirst u (keepFirst u seen x).2 y).1] := by
  cases hx : x.key u with
  | none =>
    cases hy : y.key u with
    | none => simp [keepFirst, hx, hy, countRole]; omega
    | some ky => cases hs : seen ky <;> simp [keepFirst, hx, hy, hs, countRole] <;> omega
  | some kx =>
    cases hy : y.key u with
    | none => cases hs : seen kx <;> simp [keepFirst, hx, hy, hs, countRole] <;> omega
    | some ky =>
      have rx := key_role hu hx
      have ry := key_role hu hy
      by_cases he : kx = ky
      · subst he
        cases hs : seen kx <;> simp [keepFirst, hx, hy, hs, remember, countRole, rx, ry]
      · have he' : ky ≠ kx := fun h => he h.symm
        cases hsx : seen kx <;> cases hsy : seen ky <;>
          simp [keepFirst, hx, hy, hsx, hsy, remember_other _ he, remember_other _ he', remember_comm,
            countRole] <;> omega

theorem dedup_perm {u : Bool} (hu : u = true) {l₁ l₂ : List Entry} (h : l₁.Perm l₂) :
    ∀ (seen : Key → Bool) (r : Role), countRole r (dedup u seen l₁) = countRole r (dedup u seen l₂) := by
  induction h with
  | nil => intro _ _; rfl
  | cons x _ ih => intro seen r; simp only [dedup, countRole, ih]
  | swap x y l =>
    intro seen r
    obtain ⟨hs, hc⟩ := keepFirst_swap hu seen x y r
    simp only [dedup, countRole] at hc ⊢
    rw [hs]
    omega
  | trans _ _ ih₁ ih₂ => intro seen r; rw [ih₁, ih₂]

/-- The score after `conclude_inventory` is the same for every order of the inventory,
so it does not depend on which member of a group of equal compiled code keeps its verdict. -/
theorem scoreIgnoresTheRepresentative {u : Bool} (hu : u = true) {l₁ l₂ : List Entry} (h : l₁.Perm l₂) :
    scoreSides (dedup u (fun _ => false) l₁) = scoreSides (dedup u (fun _ => false) l₂) := by
  simp only [scoreSides, dedup_perm hu h]

/-! ## A detector trial -/

/-- The rejected design: record the trial whatever it observed.
`_next_test` keeps running the detector, so each recorded trial takes the place of one test of the normal order. -/
def withRepeatedTrial (r : Rules) (trial : Observation) (normal : List Observation) : State :=
  (List.replicate normal.length trial).foldl (step r) start

/-- A trial of one recorded test before the normal order, as `_record_observation` in `Runner.pm` runs it.
With `needsKilled`, the trial counts when its state concludes `Killed`, and otherwise the job starts again from `start`.
Without it, the job records the trial whatever it observed. -/
def withDetector (r : Rules) (needsKilled : Bool) (trial : Observation) (normal : List Observation) : State :=
  if final r (step r start trial) = .killed then step r start trial
  else if needsKilled then runAll r normal
  else withRepeatedTrial r trial normal

theorem mem_split {a : Observation} : ∀ {l : List Observation}, a ∈ l → ∃ pre post, l = pre ++ a :: post
  | [], h => by simp at h
  | b :: l, h => by
    rcases List.mem_cons.mp h with h | h
    · exact ⟨[], l, by simp [h]⟩
    · obtain ⟨pre, post, hl⟩ := mem_split h
      exact ⟨b :: pre, post, by simp [hl]⟩

/-- A trial never turns a `Killed` verdict into another status. -/
theorem detectorKeepsKilled (r : Rules) {needsKilled : Bool} (hk : needsKilled = true) (trial : Observation)
    (normal : List Observation) (h : final r (runAll r normal) = .killed) :
    final r (withDetector r needsKilled trial normal) = .killed := by
  by_cases hkill : final r (step r start trial) = .killed
  · simp [withDetector, hkill]
  · simp [withDetector, hkill, hk, h]

/-- A trial either gives `Killed` or leaves the state of the normal order. -/
theorem detectorOutcome (r : Rules) {needsKilled : Bool} (hk : needsKilled = true) (trial : Observation)
    (normal : List Observation) :
    final r (withDetector r needsKilled trial normal) = .killed ∨
      withDetector r needsKilled trial normal = runAll r normal := by
  by_cases hkill : final r (step r start trial) = .killed
  · left; simp [withDetector, hkill]
  · right; simp [withDetector, hkill, hk]

/-- When the trial observation is one of the normal order, a trial keeps `Survived` and `NoCoverage`. -/
theorem detectorKeepsUndetected (r : Rules) (hg : r.decidedGuard = true) {needsKilled : Bool}
    (hk : needsKilled = true) (trial : Observation) (normal : List Observation) (hmem : trial ∈ normal)
    (hu : (final r (runAll r normal)).role = .undetected) :
    final r (withDetector r needsKilled trial normal) = final r (runAll r normal) := by
  by_cases hkill : final r (step r start trial) = .killed
  · exfalso
    have hks : (step r start trial).status = some .killed :=
      status_of_final_killed r (step_good hg good_start trial) hkill
    obtain ⟨pre, post, rfl⟩ := mem_split hmem
    have hgood : Good (pre.foldl (step r) start) := foldl_good hg pre start good_start
    have hall : runAll r (pre ++ trial :: post) =
        post.foldl (step r) (step r (pre.foldl (step r) start) trial) := by
      simp only [runAll, List.foldl_append, List.foldl_cons]
    rw [hall] at hu
    cases hpre : (pre.foldl (step r) start).status with
    | some st =>
      rw [step_of_decided hg hpre, foldl_of_decided hg hpre, final_of_decided r hpre] at hu
      exact hgood.1 st hpre hu
    | none =>
      have hk2 := killedFromStart r hks hgood hpre
      rw [foldl_of_decided hg hk2, final_of_decided r hk2] at hu
      simp [Status.role] at hu
  · simp [withDetector, hkill, hk]

/-- Under determinism, `trial = observe d` says that the detector observes in the trial
what it observes in the normal order. -/
theorem detectorWithDeterminism (r : Rules) (hg : r.decidedGuard = true) {needsKilled : Bool}
    (hk : needsKilled = true) (tests : List TestId) (observe : TestId → Observation) (d : TestId)
    (trial : Observation) (hd : d ∈ tests) (determinism : trial = observe d)
    (hu : (final r (runAll r (tests.map observe))).role = .undetected) :
    final r (withDetector r needsKilled trial (tests.map observe)) = final r (runAll r (tests.map observe)) := by
  apply detectorKeepsUndetected r hg hk _ _ _ hu
  rw [determinism, List.mem_map]
  exact ⟨d, hd, rfl⟩

/-- A trial turns `Survived` into `Killed` only when the detector is outside the normal order
or determinism fails. -/
theorem detectorTurnsSurvivedIntoKilledOnlyIf (r : Rules) (hg : r.decidedGuard = true) {needsKilled : Bool}
    (hk : needsKilled = true) (tests : List TestId) (observe : TestId → Observation) (d : TestId)
    (trial : Observation) (hs : final r (runAll r (tests.map observe)) = .survived)
    (hkill : final r (withDetector r needsKilled trial (tests.map observe)) = .killed) :
    d ∉ tests ∨ trial ≠ observe d := by
  by_cases hd : d ∈ tests
  · by_cases ht : trial = observe d
    · exfalso
      have := detectorWithDeterminism r hg hk tests observe d trial hd ht (by rw [hs]; rfl)
      rw [this, hs] at hkill
      cases hkill
    · exact Or.inr ht
  · exact Or.inl hd

/-! ## Concrete observations -/

def quiet (t : TestId) : Observation :=
  { test := t, result := .pass, served := false, loadFailed := false, bypassed := false, anomaly := none,
    invalidCall := none, readCheck := none, syntaxCheck := none }

def servedTimeout (t : TestId) : Observation := { quiet t with served := true, result := .timeout }
def unservedTimeout (t : TestId) : Observation := { quiet t with result := .timeout }
def servedFail (t : TestId) : Observation := { quiet t with served := true, result := .fail }
def conflictAt (t : TestId) : Observation := { quiet t with anomaly := some .conflictingTest }
def shimErrorAt (t : TestId) : Observation := { quiet t with anomaly := some .shimError }

end VerdictCore
