import Std
import CacheVerificationRules

namespace CacheVerification

open CacheVerificationRules

abbrev Token := Nat
abbrev Generation := Nat
abbrev Inventory := Nat
abbrev MutantId := Nat

def rounds (n k : Nat) : Nat :=
  if n = 0 then 0 else 1 + (n - 1) / k

def rotationOffset (n k sequence : Nat) : Nat :=
  (((sequence - 1) % n) * k) % n

def productionIndex (n k sequence step j : Nat) : Nat :=
  (((((sequence + step - 1) % n) * k) % n) + j) % n

def sampleIndex (n k offset step j : Nat) : Nat :=
  (offset + step * k + j) % n

private theorem mulModLeft (a b n : Nat) :
    (a % n * b) % n = (a * b) % n := by
  rw [Nat.mul_mod a b n, Nat.mul_mod (a % n) b n, Nat.mod_mod]

private theorem addModLeft (a b n : Nat) :
    (a % n + b) % n = (a + b) % n := by
  rw [Nat.add_mod a b n, Nat.add_mod (a % n) b n, Nat.mod_mod]

private theorem productionIndexEq (n k sequence step j : Nat)
    (positive : 0 < sequence) :
    productionIndex n k sequence step j =
      sampleIndex n k (rotationOffset n k sequence) step j := by
  have epoch : sequence + step - 1 = (sequence - 1) + step := by omega
  rw [productionIndex, rotationOffset, sampleIndex, epoch]
  rw [mulModLeft ((sequence - 1) + step) k n]
  rw [addModLeft (((sequence - 1) + step) * k) j n]
  rw [mulModLeft (sequence - 1) k n]
  rw [show ((sequence - 1) * k) % n + step * k + j =
      ((sequence - 1) * k) % n + (step * k + j) by omega]
  rw [addModLeft ((sequence - 1) * k) (step * k + j) n]
  simp only [Nat.add_mul, Nat.add_assoc]

private theorem roundsBound (n k : Nat) (hn : 0 < n) (hk : 0 < k) :
    n ≤ rounds n k * k := by
  have split := Nat.mod_add_div (n - 1) k
  have rem := Nat.mod_lt (n - 1) hk
  have comm : k * ((n - 1) / k) = ((n - 1) / k) * k := Nat.mul_comm _ _
  simp [rounds, Nat.ne_of_gt hn, Nat.add_mul]
  omega

private theorem ringDistance (n offset i : Nat)
    (ho : offset < n) (hi : i < n) :
    ∃ d, d < n ∧ (offset + d) % n = i := by
  by_cases h : offset ≤ i
  · refine ⟨i - offset, by omega, ?_⟩
    have sum : offset + (i - offset) = i := by omega
    rw [sum, Nat.mod_eq_of_lt hi]
  · refine ⟨n - offset + i, by omega, ?_⟩
    have sum : offset + (n - offset + i) = n + i := by omega
    rw [sum, Nat.add_mod]
    simp [Nat.mod_eq_of_lt hi]

private theorem arbitraryOffsetCoverage
    (n k offset i : Nat) (hn : 0 < n) (hk : 0 < k)
    (ho : offset < n) (hi : i < n) :
    ∃ step, step < rounds n k ∧
      ∃ j, j < k ∧ sampleIndex n k offset step j = i := by
  obtain ⟨d, hd, target⟩ := ringDistance n offset i ho hi
  have capacity := roundsBound n k hn hk
  have dCapacity : d < rounds n k * k := by omega
  have stepBound : d / k < rounds n k :=
    (Nat.div_lt_iff_lt_mul hk).2 dCapacity
  have jBound : d % k < k := Nat.mod_lt d hk
  refine ⟨d / k, stepBound, d % k, jBound, ?_⟩
  have split := Nat.mod_add_div d k
  have comm : k * (d / k) = (d / k) * k := Nat.mul_comm _ _
  have sum : offset + d / k * k + d % k = offset + d := by omega
  simpa only [sampleIndex, sum] using target

theorem stableInventoryGenerationCoveredWithinRounds
    (n k sequence i : Nat)
    (hn : 0 < n) (hk : 0 < k) (positive : 0 < sequence)
    (inside : i < n) :
    boundedRotation = true ∧
      ∃ step, step < rounds n k ∧
        ∃ j, j < k ∧ productionIndex n k sequence step j = i := by
  constructor
  · simp [boundedRotation]
  · have offsetBound : rotationOffset n k sequence < n := Nat.mod_lt _ hn
    obtain ⟨step, stepBound, j, jBound, found⟩ :=
      arbitraryOffsetCoverage n k (rotationOffset n k sequence) i
        hn hk offsetBound inside
    refine ⟨step, stepBound, j, jBound, ?_⟩
    rw [productionIndexEq n k sequence step j positive]
    exact found

structure Evidence where
  sequence : Nat
  token : Token
  generation : Generation
  ids : List MutantId
  deriving DecidableEq

structure Pending extends Evidence where
  inventory : Inventory
  deriving DecidableEq

structure State where
  sequence : Nat
  generation : Generation
  pending : Option Pending
  reusable : Bool
  baseline : Bool
  deriving DecidableEq

structure Snapshot where
  generation : Generation
  deriving DecidableEq

structure BeginResult where
  state : State
  evidence : Evidence
  deriving DecidableEq

def Pending.evidence (pending : Pending) : Evidence :=
  ⟨pending.sequence, pending.token, pending.generation, pending.ids⟩

def freshBegin (state : State) (inventory : Inventory)
    (token : Token) (ids : List MutantId) : BeginResult :=
  let sequence := state.sequence + 1
  let evidence : Evidence := ⟨sequence, token, state.generation, ids⟩
  let pending : Pending := { evidence with inventory }
  ⟨{ state with sequence, pending := some pending }, evidence⟩

def beginVerification (state : State) (inventory : Inventory)
    (token : Token) (ids : List MutantId) : BeginResult :=
  match state.pending with
  | some pending =>
      if pending.inventory == inventory &&
          pending.generation == state.generation
      then ⟨state, pending.evidence⟩
      else freshBegin state inventory token ids
  | none => freshBegin state inventory token ids

def beginFromSnapshot (state : State) (snapshot : Snapshot)
    (inventory : Inventory) (token : Token)
    (ids : List MutantId) : Option BeginResult :=
  if snapshot.generation == state.generation then
    some (beginVerification state inventory token ids)
  else none

def beginMayPublish : Option BeginResult → Bool
  | some _ => true
  | none => false

def beginUsesCacheFreeQueue : Option BeginResult → Bool
  | some _ => false
  | none => true

def interrupt (state : State) : State := state

inductive Completion where
  | retry
  | agreed
  | invalidated
  deriving DecidableEq

structure FinishResult where
  state : State
  completion : Completion
  deriving DecidableEq

def retry (state : State) : FinishResult := ⟨state, .retry⟩

def commitTransition (before after : State) (completion : Completion)
    (committed : Bool) : FinishResult :=
  if committed then ⟨after, completion⟩ else retry before

def sameEvidence (pending : Pending) (evidence : Evidence) : Bool :=
  pending.sequence == evidence.sequence &&
    pending.token == evidence.token &&
    pending.generation == evidence.generation

def finishAgreement (state : State) (evidence : Evidence)
    (committed : Bool) : FinishResult :=
  if state.generation == evidence.generation then
    match state.pending with
    | some pending =>
        if sameEvidence pending evidence then
          commitTransition state { state with pending := none }
            .agreed committed
        else retry state
    | none => retry state
  else retry state

def finishMismatch (state : State) (evidence : Evidence)
    (nextGeneration : Generation) (committed : Bool) : FinishResult :=
  if state.generation == evidence.generation then
    commitTransition state
      { state with
        generation := nextGeneration
        pending := none
        reusable := false
        baseline := false }
      .invalidated committed
  else retry state

def verify (state : State) (evidence : Evidence)
    (wellFormed complete mismatchFound : Bool)
    (nextGeneration : Generation) (committed : Bool) : FinishResult :=
  if mismatchFound then
    finishMismatch state evidence nextGeneration committed
  else if !wellFormed then retry state
  else if !complete then retry state
  else finishAgreement state evidence committed

def publishes (result : FinishResult) : Bool :=
  result.completion == .agreed

def usesCacheFreeQueue (result : FinishResult) : Bool :=
  result.completion != .agreed

theorem interruptionReplaysPending (state : State) (pending : Pending)
    (sameGeneration : pending.generation = state.generation)
    (token : Token) (ids : List MutantId) :
    beginVerification { state with pending := some pending }
      pending.inventory token ids =
      ⟨{ state with pending := some pending }, pending.evidence⟩ := by
  simp [beginVerification, sameGeneration]

theorem acceptedSnapshotUsesSameGeneration (state : State)
    (snapshot : Snapshot) (inventory : Inventory) (token : Token)
    (ids : List MutantId) (result : BeginResult)
    (accepted : beginFromSnapshot state snapshot inventory token ids = some result) :
    snapshot.generation = state.generation := by
  simp [beginFromSnapshot] at accepted
  exact accepted.1

theorem staleSnapshotCannotBegin (state : State) (snapshot : Snapshot)
    (inventory : Inventory) (token : Token) (ids : List MutantId)
    (stale : snapshot.generation ≠ state.generation) :
    beginFromSnapshot state snapshot inventory token ids = none := by
  simp [beginFromSnapshot, stale]

theorem staleSnapshotCannotPublish (state : State) (snapshot : Snapshot)
    (inventory : Inventory) (token : Token) (ids : List MutantId)
    (stale : snapshot.generation ≠ state.generation) :
    let result := beginFromSnapshot state snapshot inventory token ids
    beginMayPublish result = false ∧ beginUsesCacheFreeQueue result = true := by
  simp [beginFromSnapshot, stale, beginMayPublish, beginUsesCacheFreeQueue]

theorem interruptedStateIsUnchanged (state : State) :
    interrupt state = state := rfl

theorem completeAgreementClearsPending (state : State)
    (pending : Pending) :
    let before := { state with
      generation := pending.generation
      pending := some pending }
    let result := verify before pending.evidence true true false
      pending.generation true
    result.completion = .agreed ∧
      result.state.pending = none ∧
      result.state.reusable = before.reusable := by
  simp [verify, finishAgreement, Pending.evidence, sameEvidence,
    commitTransition]

theorem nextAcceptedSampleUsesSuccessorSequence (state : State)
    (pending : Pending) (token : Token) (ids : List MutantId) :
    let before := { state with
      sequence := pending.sequence
      generation := pending.generation
      pending := some pending }
    let agreement := finishAgreement before pending.evidence true
    let next := beginVerification agreement.state pending.inventory token ids
    next.evidence.sequence = pending.sequence + 1 := by
  simp [finishAgreement, beginVerification, freshBegin,
    Pending.evidence, sameEvidence, commitTransition]

theorem partialAgreementRetries (state : State) (evidence : Evidence)
    (nextGeneration : Generation) :
    verify state evidence true false false nextGeneration true = retry state := by
  simp [verify]

theorem malformedAgreementRetries (state : State) (evidence : Evidence)
    (nextGeneration : Generation) :
    verify state evidence false false false nextGeneration true = retry state := by
  simp [verify]

theorem partialMismatchInvalidates (state : State)
    (evidence : Evidence) (nextGeneration : Generation)
    (sameGeneration : state.generation = evidence.generation) :
    let result := verify state evidence true false true nextGeneration true
    result.completion = .invalidated ∧
      result.state.pending = none ∧
      result.state.reusable = false ∧
      result.state.baseline = false := by
  simp [verify, finishMismatch, sameGeneration, commitTransition]

theorem malformedPartialMismatchInvalidates (state : State)
    (evidence : Evidence) (nextGeneration : Generation)
    (sameGeneration : state.generation = evidence.generation) :
    let result := verify state evidence false false true nextGeneration true
    result.completion = .invalidated ∧
      result.state.pending = none ∧
      result.state.reusable = false ∧
      result.state.baseline = false := by
  simp [verify, finishMismatch, sameGeneration, commitTransition]

theorem lateSameGenerationMismatchInvalidates
    (state : State) (pending : Pending)
    (nextGeneration : Generation) :
    let before := { state with
      generation := pending.generation
      pending := some pending
      reusable := true
      baseline := true }
    let agreement := finishAgreement before pending.evidence true
    let mismatch := finishMismatch agreement.state pending.evidence
      nextGeneration true
    mismatch.completion = .invalidated ∧
      mismatch.state.pending = none ∧
      mismatch.state.reusable = false ∧
      mismatch.state.baseline = false := by
  simp [finishAgreement, finishMismatch, Pending.evidence,
    sameEvidence, commitTransition]

theorem staleGenerationCompletionIsNoOp (state : State)
    (evidence : Evidence) (nextGeneration : Generation)
    (stale : state.generation ≠ evidence.generation) :
    finishAgreement state evidence true = retry state ∧
      finishMismatch state evidence nextGeneration true = retry state := by
  simp [finishAgreement, finishMismatch, stale]

theorem rollbackIdentity (state : State) (evidence : Evidence)
    (nextGeneration : Generation) :
    (finishAgreement state evidence false).state = state ∧
      (finishMismatch state evidence nextGeneration false).state = state := by
  constructor
  · cases h : state.pending <;>
      simp [finishAgreement, h, commitTransition, retry]
  · simp [finishMismatch, commitTransition, retry]

theorem publicationRequiresAcceptedAgreement (result : FinishResult)
    (published : publishes result = true) :
    result.completion = .agreed := by
  simpa [publishes] using published

theorem staleCompletionRetriesWithoutCache (state : State)
    (evidence : Evidence) (stale : state.generation ≠ evidence.generation) :
    let result := finishAgreement state evidence true
    result.completion = .retry ∧ usesCacheFreeQueue result = true := by
  simp [finishAgreement, stale, usesCacheFreeQueue, retry]

theorem generationCoverageIsSourceBound :
    generationCoversReusableContent = true := by
  simp [generationCoversReusableContent]

theorem snapshotReadIsSourceBound :
    recordsAndGenerationShareSnapshot = true := by
  simp [recordsAndGenerationShareSnapshot]

theorem snapshotBeginIsSourceBound :
    beginRequiresSnapshotGeneration = true := by
  simp [beginRequiresSnapshotGeneration]

theorem snapshotRetryIsSourceBound :
    staleSnapshotRetriesWithoutCache = true := by
  simp [staleSnapshotRetriesWithoutCache]

theorem serializedTransactionIsSourceBound :
    verificationUsesSerializedTransaction = true := by
  simp [verificationUsesSerializedTransaction]

theorem replayGenerationIsSourceBound :
    pendingReplayRequiresGeneration = true := by
  simp [pendingReplayRequiresGeneration]

theorem tokenIdentityIsSourceBound :
    tokenBindsInventoryGenerationSequence = true := by
  simp [tokenBindsInventoryGenerationSequence]

theorem agreementGuardIsSourceBound :
    agreementRequiresCurrentPending = true := by
  simp [agreementRequiresCurrentPending]

theorem mismatchGuardIsSourceBound :
    mismatchRequiresCurrentGeneration = true := by
  simp [mismatchRequiresCurrentGeneration]

theorem atomicRejectionIsSourceBound : rejectionIsAtomic = true := by
  simp [rejectionIsAtomic]

theorem rollbackIsSourceBound : rollbackRestoresState = true := by
  simp [rollbackRestoresState]

theorem interruptionIsSourceBound : interruptionPrecedesCompletion = true := by
  simp [interruptionPrecedesCompletion]

theorem observationSetIsSourceBound : observationSetValidated = true := by
  simp [observationSetValidated]

theorem completeSampleIsSourceBound : completeSampleRequired = true := by
  simp [completeSampleRequired]

theorem mismatchDominanceIsSourceBound : mismatchDominatesMalformed = true := by
  simp [mismatchDominatesMalformed]

theorem publicationGateIsSourceBound :
    CacheVerificationRules.publicationRequiresAcceptedAgreement = true := by
  simp [CacheVerificationRules.publicationRequiresAcceptedAgreement]

theorem staleRetryIsSourceBound :
    CacheVerificationRules.staleCompletionRetriesWithoutCache = true := by
  simp [CacheVerificationRules.staleCompletionRetriesWithoutCache]

inductive VerdictClass (T : Type) where
  | noCoverage
  | killed (detector : T)
  | settled
  deriving DecidableEq

def observations {T α : Type} (observe : T → α) (tests : List T) : List (T × α) :=
  tests.map fun test => (test, observe test)

def throughTest {T : Type} [DecidableEq T] (detector : T) : List T → List T
  | [] => []
  | test :: rest => if test = detector then [test] else test :: throughTest detector rest

structure VerdictRules (T α V : Type) [DecidableEq T] where
  judge : List (T × α) → V
  classify : V → VerdictClass T
  killedThroughDetector :
    ∀ (tests₁ tests₂ : List T) (observe₁ observe₂ : T → α) (detector : T),
      classify (judge (observations observe₁ tests₁)) = .killed detector →
      throughTest detector tests₁ = throughTest detector tests₂ →
      (∀ test ∈ throughTest detector tests₁, observe₁ test = observe₂ test) →
      judge (observations observe₂ tests₂) = judge (observations observe₁ tests₁)

structure KeyParts (T P : Type) where
  digest : List P → P
  name : T → P
  noneMark : P
  throughMark : P
  trialMark : P

structure ReuseWorld (T P α : Type) where
  shared : P
  mutation : P
  tests : List T
  reusable : T → Bool
  inputs : T → List P
  observe : T → α
  compileReads : List (P × P)
  digestOf : P → Option P
  mayRead : Bool
  hint : Option T
  trials : Bool
  eligible : T → Bool

structure StoredVerdict (P V : Type) where
  verdict : V
  inputs : P
  compileInputs : Option (List (P × P))
  trial : Bool

section Reuse

variable {T P α V : Type} [DecidableEq T] [DecidableEq P]

def testFact (K : KeyParts T P) (w : ReuseWorld T P α) (test : T) : Option P :=
  if w.reusable test then
    some (K.digest (if factCoversRunInputs then w.shared :: K.name test :: w.inputs test
      else K.name test :: w.inputs test))
  else none

def testPairs (K : KeyParts T P) (w : ReuseWorld T P α) : List T → Option (List P)
  | [] => some []
  | test :: rest =>
      match testFact K w test, testPairs K w rest with
      | some fact, some pairs =>
          some (if keyIncludesTestFacts then K.name test :: fact :: pairs else K.name test :: pairs)
      | _, _ => none

def killedNeeded (detector : T) (tests : List T) : List T :=
  if killedKeyEndsAtDetector then throughTest detector tests else tests

def verdictKey (K : KeyParts T P) (w : ReuseWorld T P α) : VerdictClass T → Option P
  | .noCoverage =>
      if noCoverageKeyNeedsNoTests = true ∧ w.tests ≠ [] then none
      else some (K.digest [w.shared, w.mutation, K.noneMark])
  | .killed detector =>
      match testFact K w detector with
      | none => none
      | some fact =>
          if detector ∈ w.tests then
            if w.tests.head? = some detector then some (K.digest [fact, w.mutation])
            else (testPairs K w (killedNeeded detector w.tests)).map fun pairs =>
              K.digest (K.digest [w.mutation, K.throughMark] :: pairs)
          else none
  | .settled => (testPairs K w w.tests).map fun pairs => K.digest (w.mutation :: pairs)

def hinted (hint : Option T) (tests : List T) : List T :=
  match hint with
  | some first => if first ∈ tests then first :: tests.erase first else tests
  | none => tests

def runOrder (w : ReuseWorld T P α) : List T :=
  if cacheDisablesDetectorHints then w.tests else hinted w.hint w.tests

def rerun (R : VerdictRules T α V) (w : ReuseWorld T P α) : V :=
  R.judge (observations w.observe (runOrder w))

def trialRun (R : VerdictRules T α V) (w : ReuseWorld T P α) (detector : T) : V :=
  R.judge (observations w.observe [detector])

/-- A measurement tries the recorded detector alone while trials are on and the detector is
eligible, and keeps the verdict of the trial when that detector kills the mutant.
The flag tells whether the trial gave the verdict. -/
def measure (R : VerdictRules T α V) (w : ReuseWorld T P α) : Option T → V × Bool
  | some detector =>
      if w.trials = true ∧ w.eligible detector = true ∧
          R.classify (trialRun R w detector) = .killed detector then
        (trialRun R w detector, true)
      else (rerun R w, false)
  | none => (rerun R w, false)

def trialKey (K : KeyParts T P) (w : ReuseWorld T P α) (detector : T) : Option P :=
  if trialReuseNeedsTrials = true ∧ w.trials = false then none
  else if trialReuseNeedsEligibleDetector = true ∧ w.eligible detector = false then none
  else (testFact K w detector).map fun fact =>
    K.digest (if trialKeyIncludesDetectorFacts then [w.mutation, K.trialMark, K.name detector, fact]
      else [w.mutation, K.trialMark, K.name detector])

def storedKey (R : VerdictRules T α V) (K : KeyParts T P) (w : ReuseWorld T P α) (trial : Bool)
    (verdict : V) : Option P :=
  if trial then
    match R.classify verdict with
    | .killed detector => trialKey K w detector
    | _ => none
  else verdictKey K w (R.classify verdict)

def saveVerdict (R : VerdictRules T α V) (K : KeyParts T P) (w : ReuseWorld T P α)
    (observed : Bool) : Option (StoredVerdict P V) :=
  (verdictKey K w (R.classify (rerun R w))).map fun key =>
    { verdict := rerun R w, inputs := key,
      compileInputs := if observed then some w.compileReads else none, trial := false }

def saveMeasured (R : VerdictRules T α V) (K : KeyParts T P) (w : ReuseWorld T P α)
    (recorded : Option T) (observed : Bool) : Option (StoredVerdict P V) :=
  let trial := (measure R w recorded).2 && trialVerdictsKeepTrialKey
  (storedKey R K w trial (measure R w recorded).1).map fun key =>
    { verdict := (measure R w recorded).1, inputs := key,
      compileInputs := if observed then some w.compileReads else none, trial := trial }

def compileReadsAgree (w : ReuseWorld T P α) (reads : List (P × P)) : Bool :=
  reads.all fun read => decide (w.digestOf read.1 = some read.2)

def reuseVerdict (R : VerdictRules T α V) (K : KeyParts T P) (w : ReuseWorld T P α)
    (stored : StoredVerdict P V) : Option V :=
  match storedKey R K w stored.trial stored.verdict with
  | none => none
  | some key =>
      if reuseComparesKey = true ∧ key ≠ stored.inputs then none
      else if unobservedCompileReadsNeedStaticCheck = true ∧ stored.compileInputs = none ∧
          w.mayRead = true then none
      else if compileReadsCompared = true ∧
          compileReadsAgree w (stored.compileInputs.getD []) = false then none
      else some stored.verdict

private theorem throughTestHead (detector : T) (tests : List T) :
    (throughTest detector tests).head? = tests.head? := by
  cases tests with
  | nil => rfl
  | cons test rest => by_cases same : test = detector <;> simp [throughTest, same]

private theorem throughTestHasDetector (detector : T) :
    ∀ tests : List T, detector ∈ tests → detector ∈ throughTest detector tests
  | [], inside => by simp at inside
  | test :: rest, inside => by
      by_cases same : test = detector
      · simp [throughTest, same]
      · have later : detector ∈ rest := by
          rcases List.mem_cons.mp inside with first | later
          · exact absurd first.symm same
          · exact later
        simp [throughTest, same, throughTestHasDetector detector rest later]

private theorem throughTestWithin (detector : T) :
    ∀ tests : List T, ∀ test ∈ throughTest detector tests, test ∈ tests
  | [], test, inside => by simp [throughTest] at inside
  | first :: rest, test, inside => by
      by_cases same : first = detector
      · have : test = first := by simpa [throughTest, same] using inside
        simp [this]
      · have : test = first ∨ test ∈ throughTest detector rest := by
          simpa [throughTest, same] using inside
        rcases this with head | later
        · simp [head]
        · exact List.mem_cons_of_mem _ (throughTestWithin detector rest test later)

omit [DecidableEq T] [DecidableEq P] in
private theorem testPairsCons (K : KeyParts T P) (w : ReuseWorld T P α) (test : T)
    (rest : List T) (pairs : List P) :
    testPairs K w (test :: rest) = some pairs ↔
      ∃ fact tail, testFact K w test = some fact ∧ testPairs K w rest = some tail ∧
        (if keyIncludesTestFacts then K.name test :: fact :: tail
          else K.name test :: tail) = pairs := by
  cases hFact : testFact K w test <;> cases hRest : testPairs K w rest <;>
    simp [testPairs, hFact, hRest]

omit [DecidableEq T] [DecidableEq P] in
private theorem testPairsCongr (K : KeyParts T P) (w₁ w₂ : ReuseWorld T P α) :
    ∀ tests : List T, (∀ test ∈ tests, testFact K w₂ test = testFact K w₁ test) →
      testPairs K w₂ tests = testPairs K w₁ tests
  | [], _ => rfl
  | test :: rest, same => by
      simp only [testPairs]
      rw [same test (List.mem_cons_self ..),
        testPairsCongr K w₁ w₂ rest (fun other inside => same other (List.mem_cons_of_mem _ inside))]

omit [DecidableEq T] [DecidableEq P] in
private theorem testPairsLength (K : KeyParts T P) (w : ReuseWorld T P α)
    (withFacts : keyIncludesTestFacts = true) :
    ∀ (tests : List T) (pairs : List P), testPairs K w tests = some pairs →
      pairs.length = 2 * tests.length
  | [], pairs, found => by simp [testPairs] at found; simp [← found]
  | test :: rest, pairs, found => by
      obtain ⟨_, tail, _, restFound, rfl⟩ := (testPairsCons K w test rest pairs).mp found
      simp [withFacts, testPairsLength K w withFacts rest tail restFound]
      omega

omit [DecidableEq T] [DecidableEq P] in
private theorem testPairsAgree (K : KeyParts T P)
    (nameInjective : ∀ a b, K.name a = K.name b → a = b)
    (withFacts : keyIncludesTestFacts = true) (w₁ w₂ : ReuseWorld T P α) :
    ∀ (tests₁ tests₂ : List T) (pairs : List P),
      testPairs K w₁ tests₁ = some pairs → testPairs K w₂ tests₂ = some pairs →
        tests₁ = tests₂ ∧ ∀ test ∈ tests₁, ∃ fact,
          testFact K w₁ test = some fact ∧ testFact K w₂ test = some fact
  | [], [], _, _, _ => by simp
  | [], test :: rest, pairs, found₁, found₂ => by
      simp only [testPairs, Option.some.injEq] at found₁
      subst found₁
      obtain ⟨_, _, _, _, shape⟩ := (testPairsCons K w₂ test rest []).mp found₂
      simp [withFacts] at shape
  | test :: rest, [], pairs, found₁, found₂ => by
      simp only [testPairs, Option.some.injEq] at found₂
      subst found₂
      obtain ⟨_, _, _, _, shape⟩ := (testPairsCons K w₁ test rest []).mp found₁
      simp [withFacts] at shape
  | test₁ :: rest₁, test₂ :: rest₂, pairs, found₁, found₂ => by
      obtain ⟨fact₁, tail₁, hFact₁, hRest₁, rfl⟩ := (testPairsCons K w₁ test₁ rest₁ pairs).mp found₁
      obtain ⟨fact₂, tail₂, hFact₂, hRest₂, shape⟩ :=
        (testPairsCons K w₂ test₂ rest₂ _).mp found₂
      simp only [withFacts, ↓reduceIte, List.cons.injEq] at shape
      obtain ⟨sameName, sameFact, sameTail⟩ := shape
      have sameTest := nameInjective _ _ sameName
      subst sameTest sameFact sameTail
      obtain ⟨sameRest, restFacts⟩ :=
        testPairsAgree K nameInjective withFacts w₁ w₂ rest₁ rest₂ _ hRest₁ hRest₂
      refine ⟨by rw [sameRest], ?_⟩
      intro test inside
      rcases List.mem_cons.mp inside with first | later
      · exact ⟨_, first ▸ hFact₁, first ▸ hFact₂⟩
      · exact restFacts test later

omit [DecidableEq T] [DecidableEq P] in
private theorem testFactAgree (K : KeyParts T P)
    (injective : ∀ a b, K.digest a = K.digest b → a = b)
    (withRunInputs : factCoversRunInputs = true) (w₁ w₂ : ReuseWorld T P α) (test : T) (fact : P)
    (found₁ : testFact K w₁ test = some fact) (found₂ : testFact K w₂ test = some fact) :
    w₁.shared = w₂.shared ∧ w₁.inputs test = w₂.inputs test := by
  cases reusable₁ : w₁.reusable test <;> cases reusable₂ : w₂.reusable test <;>
    simp [testFact, reusable₁, reusable₂, withRunInputs] at found₁ found₂
  have same := injective _ _ (found₁.trans found₂.symm)
  simp only [List.cons.injEq] at same
  exact ⟨same.1, same.2.2⟩

private theorem reuseConditions (R : VerdictRules T α V) (K : KeyParts T P)
    (w : ReuseWorld T P α) (stored : StoredVerdict P V) (verdict : V)
    (reused : reuseVerdict R K w stored = some verdict) :
    verdict = stored.verdict ∧
      ∃ key, storedKey R K w stored.trial stored.verdict = some key ∧
        ¬(reuseComparesKey = true ∧ key ≠ stored.inputs) ∧
        ¬(unobservedCompileReadsNeedStaticCheck = true ∧ stored.compileInputs = none ∧
          w.mayRead = true) ∧
        ¬(compileReadsCompared = true ∧
          compileReadsAgree w (stored.compileInputs.getD []) = false) := by
  unfold reuseVerdict at reused
  split at reused
  · contradiction
  next key found =>
    split at reused
    · contradiction
    next compared =>
      split at reused
      · contradiction
      next unobserved =>
        split at reused
        · contradiction
        next unchecked =>
          exact ⟨(Option.some.inj reused).symm, key, found, compared, unobserved, unchecked⟩

private theorem reuseSucceeds (R : VerdictRules T α V) (K : KeyParts T P)
    (w : ReuseWorld T P α) (stored : StoredVerdict P V)
    (found : storedKey R K w stored.trial stored.verdict = some stored.inputs)
    (checked : stored.compileInputs = none → w.mayRead = false)
    (agree : compileReadsAgree w (stored.compileInputs.getD []) = true) :
    reuseVerdict R K w stored = some stored.verdict := by
  unfold reuseVerdict
  split
  next missing => rw [found] at missing; contradiction
  next key present =>
    rw [found] at present
    obtain rfl := Option.some.inj present
    split
    next compared => exact absurd rfl compared.2
    next =>
      split
      next unobserved => exact absurd unobserved.2.2 (by simp [checked unobserved.2.1])
      next =>
        split
        next unchecked => exact absurd (agree.symm.trans unchecked.2) (by decide)
        next => rfl

private theorem throughTestOfHead (detector : T) (tests : List T)
    (first : tests.head? = some detector) : throughTest detector tests = [detector] := by
  cases tests with
  | nil => simp at first
  | cons test rest =>
      simp only [List.head?_cons, Option.some.injEq] at first
      simp [throughTest, first]

private theorem neededDecidesThrough (detector : T) (tests₁ tests₂ : List T)
    (same : killedNeeded detector tests₁ = killedNeeded detector tests₂) :
    throughTest detector tests₁ = throughTest detector tests₂ ∧
      ∀ test ∈ throughTest detector tests₁, test ∈ killedNeeded detector tests₁ := by
  by_cases ends : killedKeyEndsAtDetector = true
  · simp only [killedNeeded, ends, ↓reduceIte] at same ⊢
    exact ⟨same, fun _ inside => inside⟩
  · simp only [killedNeeded, ends, Bool.false_eq_true, ↓reduceIte] at same ⊢
    exact ⟨by rw [same], throughTestWithin detector tests₁⟩

omit [DecidableEq P] in
private theorem killedKeyCases (K : KeyParts T P) (w : ReuseWorld T P α) (detector : T)
    (key : P) (found : verdictKey K w (.killed detector) = some key) :
    ∃ fact, testFact K w detector = some fact ∧
      ((w.tests.head? = some detector ∧ K.digest [fact, w.mutation] = key) ∨
        ∃ pairs, testPairs K w (killedNeeded detector w.tests) = some pairs ∧
          K.digest (K.digest [w.mutation, K.throughMark] :: pairs) = key) := by
  simp only [verdictKey] at found
  split at found
  · contradiction
  next fact present =>
    refine ⟨fact, present, ?_⟩
    split at found
    · split at found
      next head => exact Or.inl ⟨head, Option.some.inj found⟩
      next =>
        cases pairsFound : testPairs K w (killedNeeded detector w.tests) with
        | none => simp [pairsFound] at found
        | some pairs => exact Or.inr ⟨pairs, rfl, by simpa [pairsFound] using found⟩
    · contradiction

private theorem killedKeysAgree (K : KeyParts T P)
    (injective : ∀ a b, K.digest a = K.digest b → a = b)
    (nameInjective : ∀ a b, K.name a = K.name b → a = b)
    (withFacts : keyIncludesTestFacts = true) (w₁ w₂ : ReuseWorld T P α) (detector : T)
    (key : P) (found₁ : verdictKey K w₁ (.killed detector) = some key)
    (found₂ : verdictKey K w₂ (.killed detector) = some key) :
    w₁.mutation = w₂.mutation ∧ throughTest detector w₁.tests = throughTest detector w₂.tests ∧
      ∀ test ∈ throughTest detector w₁.tests, ∃ fact,
        testFact K w₁ test = some fact ∧ testFact K w₂ test = some fact := by
  obtain ⟨fact₁, fact₁Found, shape₁⟩ := killedKeyCases K w₁ detector key found₁
  obtain ⟨fact₂, fact₂Found, shape₂⟩ := killedKeyCases K w₂ detector key found₂
  rcases shape₁ with ⟨head₁, digest₁⟩ | ⟨pairs₁, pairs₁Found, digest₁⟩ <;>
    rcases shape₂ with ⟨head₂, digest₂⟩ | ⟨pairs₂, pairs₂Found, digest₂⟩
  · obtain ⟨sameFact, sameTail⟩ := List.cons.inj (injective _ _ (digest₁.trans digest₂.symm))
    obtain ⟨sameMutation, -⟩ := List.cons.inj sameTail
    subst sameFact
    refine ⟨sameMutation, by rw [throughTestOfHead detector w₁.tests head₁,
      throughTestOfHead detector w₂.tests head₂], ?_⟩
    intro test inside
    rw [throughTestOfHead detector w₁.tests head₁, List.mem_singleton] at inside
    subst inside
    exact ⟨_, fact₁Found, fact₂Found⟩
  · have lengths := testPairsLength K w₂ withFacts _ pairs₂ pairs₂Found
    rw [(List.cons.inj (injective _ _ (digest₂.trans digest₁.symm))).2] at lengths
    simp only [List.length_cons, List.length_nil] at lengths
    omega
  · have lengths := testPairsLength K w₁ withFacts _ pairs₁ pairs₁Found
    rw [(List.cons.inj (injective _ _ (digest₁.trans digest₂.symm))).2] at lengths
    simp only [List.length_cons, List.length_nil] at lengths
    omega
  · obtain ⟨sameMark, samePairs⟩ := List.cons.inj (injective _ _ (digest₁.trans digest₂.symm))
    have sameMutation := (List.cons.inj (injective _ _ sameMark)).1
    subst samePairs
    obtain ⟨sameNeeded, facts⟩ :=
      testPairsAgree K nameInjective withFacts w₁ w₂ _ _ _ pairs₁Found pairs₂Found
    obtain ⟨sameThrough, within⟩ := neededDecidesThrough detector w₁.tests w₂.tests sameNeeded
    exact ⟨sameMutation, sameThrough, fun test inside => facts test (within test inside)⟩

omit [DecidableEq P] in
private theorem settledKeysAgree (K : KeyParts T P)
    (injective : ∀ a b, K.digest a = K.digest b → a = b)
    (nameInjective : ∀ a b, K.name a = K.name b → a = b)
    (withFacts : keyIncludesTestFacts = true) (w₁ w₂ : ReuseWorld T P α) (key : P)
    (found₁ : verdictKey K w₁ .settled = some key) (found₂ : verdictKey K w₂ .settled = some key) :
    w₁.mutation = w₂.mutation ∧ w₁.tests = w₂.tests ∧ ∀ test ∈ w₁.tests, ∃ fact,
      testFact K w₁ test = some fact ∧ testFact K w₂ test = some fact := by
  simp only [verdictKey] at found₁ found₂
  cases pairs₁Found : testPairs K w₁ w₁.tests with
  | none => simp [pairs₁Found] at found₁
  | some pairs₁ =>
  cases pairs₂Found : testPairs K w₂ w₂.tests with
  | none => simp [pairs₂Found] at found₂
  | some pairs₂ =>
  simp only [pairs₁Found, pairs₂Found, Option.map_some, Option.some.injEq] at found₁ found₂
  obtain ⟨sameMutation, samePairs⟩ := List.cons.inj (injective _ _ (found₁.trans found₂.symm))
  subst samePairs
  obtain ⟨sameTests, facts⟩ :=
    testPairsAgree K nameInjective withFacts w₁ w₂ _ _ _ pairs₁Found pairs₂Found
  exact ⟨sameMutation, sameTests, facts⟩

theorem reusedVerdictEqualsRerun (R : VerdictRules T α V) (K : KeyParts T P)
    (injective : ∀ a b, K.digest a = K.digest b → a = b)
    (nameInjective : ∀ a b, K.name a = K.name b → a = b)
    (w₁ w₂ : ReuseWorld T P α)
    (determined : ∀ test, w₁.shared = w₂.shared → w₁.mutation = w₂.mutation →
      w₁.inputs test = w₂.inputs test →
      (∀ path digest, (path, digest) ∈ w₁.compileReads → w₂.digestOf path = some digest) →
      w₁.observe test = w₂.observe test)
    (staticCheck : w₁.mayRead = false → w₁.compileReads = [])
    (staticCheckFollowsMutation : w₁.mutation = w₂.mutation → w₁.mayRead = w₂.mayRead)
    (observed : Bool) (stored : StoredVerdict P V) (verdict : V)
    (saved : saveVerdict R K w₁ observed = some stored)
    (reused : reuseVerdict R K w₂ stored = some verdict) : verdict = rerun R w₂ := by
  unfold saveVerdict at saved
  cases key₁Found : verdictKey K w₁ (R.classify (rerun R w₁)) with
  | none => simp [key₁Found] at saved
  | some key₁ =>
  simp only [key₁Found, Option.map_some, Option.some.injEq] at saved
  subst saved
  obtain ⟨same, key₂, key₂Found, compared, unobserved, unchecked⟩ :=
    reuseConditions R K w₂ _ verdict reused
  subst same
  simp only [storedKey, Bool.false_eq_true, ↓reduceIte] at key₂Found compared unobserved unchecked ⊢
  have sameKey : key₂ = key₁ := by
    by_cases differ : key₂ = key₁
    · exact differ
    · exact (compared ⟨by simp [reuseComparesKey], differ⟩).elim
  subst sameKey
  have order₁ : runOrder w₁ = w₁.tests := by simp [runOrder, cacheDisablesDetectorHints]
  have order₂ : runOrder w₂ = w₂.tests := by simp [runOrder, cacheDisablesDetectorHints]
  have readsAgree : w₁.mutation = w₂.mutation →
      ∀ path digest, (path, digest) ∈ w₁.compileReads → w₂.digestOf path = some digest := by
    intro sameMutation path digest inside
    cases observed with
    | true =>
        have agree : compileReadsAgree w₂ w₁.compileReads = true := by
          by_cases agreeing : compileReadsAgree w₂ w₁.compileReads = true
          · exact agreeing
          · exact (unchecked ⟨by simp [compileReadsCompared], by simpa using agreeing⟩).elim
        simp only [compileReadsAgree, List.all_eq_true, decide_eq_true_eq] at agree
        exact agree (path, digest) inside
    | false =>
        have quiet : w₂.mayRead = false := by
          by_cases loud : w₂.mayRead = true
          · exact (unobserved ⟨by simp [unobservedCompileReadsNeedStaticCheck], by simp,
              loud⟩).elim
          · simpa using loud
        rw [staticCheck (by rw [staticCheckFollowsMutation sameMutation]; exact quiet)] at inside
        simp at inside
  have factsDecide : w₁.mutation = w₂.mutation → ∀ test fact,
      testFact K w₁ test = some fact → testFact K w₂ test = some fact →
        w₁.shared = w₂.shared ∧ w₁.observe test = w₂.observe test := by
    intro sameMutation test fact found₁ found₂
    obtain ⟨sameShared, sameInputs⟩ :=
      testFactAgree K injective (by simp [factCoversRunInputs]) w₁ w₂ test fact found₁ found₂
    exact ⟨sameShared, determined test sameShared sameMutation sameInputs (readsAgree sameMutation)⟩
  have withFacts : keyIncludesTestFacts = true := by simp [keyIncludesTestFacts]
  have judged₁ : rerun R w₁ = R.judge (observations w₁.observe w₁.tests) := by
    unfold rerun
    rw [order₁]
  have judged₂ : rerun R w₂ = R.judge (observations w₂.observe w₂.tests) := by
    unfold rerun
    rw [order₂]
  suffices sameRun : R.classify (rerun R w₁) ≠ .noCoverage → rerun R w₂ = rerun R w₁ by
    by_cases noCoverage : R.classify (rerun R w₁) = .noCoverage
    · have empty : w₂.tests = [] := by
        by_cases nonempty : w₂.tests = []
        · exact nonempty
        · rw [noCoverage] at key₂Found
          simp [verdictKey, noCoverageKeyNeedsNoTests, nonempty] at key₂Found
      have saving : w₁.tests = [] := by
        by_cases nonempty : w₁.tests = []
        · exact nonempty
        · rw [noCoverage] at key₁Found
          simp [verdictKey, noCoverageKeyNeedsNoTests, nonempty] at key₁Found
      simp only [judged₁, judged₂, saving, empty, observations, List.map_nil]
    · exact (sameRun noCoverage).symm
  intro notNoCoverage
  rw [judged₁, judged₂]
  cases classified : R.classify (rerun R w₁) with
  | noCoverage => exact absurd classified notNoCoverage
  | settled =>
      rw [classified] at key₁Found key₂Found
      obtain ⟨sameMutation, sameTests, facts⟩ :=
        settledKeysAgree K injective nameInjective withFacts w₁ w₂ _ key₁Found key₂Found
      unfold observations
      rw [← sameTests]
      congr 1
      apply List.map_congr_left
      intro test inside
      obtain ⟨fact, found₁, found₂⟩ := facts test inside
      simp only [(factsDecide sameMutation test fact found₁ found₂).2]
  | killed detector =>
      rw [classified] at key₁Found key₂Found
      rw [judged₁] at classified
      obtain ⟨sameMutation, sameThrough, facts⟩ :=
        killedKeysAgree K injective nameInjective withFacts w₁ w₂ detector _ key₁Found key₂Found
      apply R.killedThroughDetector w₁.tests w₂.tests w₁.observe w₂.observe detector classified
        sameThrough
      intro test inside
      obtain ⟨fact, found₁, found₂⟩ := facts test inside
      exact (factsDecide sameMutation test fact found₁ found₂).2

omit [DecidableEq P] in
private theorem killedKeyHasDetector (K : KeyParts T P) (w : ReuseWorld T P α) (detector : T)
    (key : P) (found : verdictKey K w (.killed detector) = some key) : detector ∈ w.tests := by
  by_cases inside : detector ∈ w.tests
  · exact inside
  · cases fact : testFact K w detector <;> simp [verdictKey, fact, inside] at found

omit [DecidableEq P] in
private theorem killedKeyFollowsPrefix (K : KeyParts T P) (w₁ w₂ : ReuseWorld T P α)
    (detector : T) (ends : killedKeyEndsAtDetector = true)
    (sameShared : w₂.shared = w₁.shared) (sameMutation : w₂.mutation = w₁.mutation)
    (sameThrough : throughTest detector w₂.tests = throughTest detector w₁.tests)
    (sameFacts : ∀ test ∈ throughTest detector w₁.tests,
      w₂.reusable test = w₁.reusable test ∧ w₂.inputs test = w₁.inputs test)
    (inside : detector ∈ w₁.tests) :
    verdictKey K w₂ (.killed detector) = verdictKey K w₁ (.killed detector) := by
  have factSame : ∀ test ∈ throughTest detector w₁.tests,
      testFact K w₂ test = testFact K w₁ test := by
    intro test within
    obtain ⟨sameReusable, sameInputs⟩ := sameFacts test within
    simp only [testFact, sameReusable, sameInputs, sameShared]
  have inside₂ : detector ∈ w₂.tests :=
    throughTestWithin detector w₂.tests detector
      (sameThrough ▸ throughTestHasDetector detector w₁.tests inside)
  have sameHead : w₂.tests.head? = w₁.tests.head? := by
    rw [← throughTestHead detector w₂.tests, sameThrough, throughTestHead]
  have sameNeeded : killedNeeded detector w₂.tests = killedNeeded detector w₁.tests := by
    simp only [killedNeeded, ends, ↓reduceIte, sameThrough]
  have needFacts : ∀ test ∈ killedNeeded detector w₁.tests,
      testFact K w₂ test = testFact K w₁ test := by
    simp only [killedNeeded, ends, ↓reduceIte]
    exact factSame
  simp only [verdictKey, factSame detector (throughTestHasDetector detector w₁.tests inside),
    inside, inside₂, ↓reduceIte, sameHead, sameMutation, sameNeeded,
    testPairsCongr K w₁ w₂ _ needFacts]

theorem killedReuseNeedsOnlyTestsThroughDetector (R : VerdictRules T α V) (K : KeyParts T P)
    (w₁ w₂ : ReuseWorld T P α) (detector : T)
    (killed : R.classify (rerun R w₁) = .killed detector)
    (sameShared : w₂.shared = w₁.shared) (sameMutation : w₂.mutation = w₁.mutation)
    (sameThrough : throughTest detector w₂.tests = throughTest detector w₁.tests)
    (sameFacts : ∀ test ∈ throughTest detector w₁.tests,
      w₂.reusable test = w₁.reusable test ∧ w₂.inputs test = w₁.inputs test)
    (observed : Bool) (readsChecked : observed = true ∨ w₂.mayRead = false)
    (readsAgree : ∀ read ∈ w₁.compileReads, w₂.digestOf read.1 = some read.2)
    (stored : StoredVerdict P V) (saved : saveVerdict R K w₁ observed = some stored) :
    reuseVerdict R K w₂ stored = some stored.verdict := by
  have ends : killedKeyEndsAtDetector = true := by simp [killedKeyEndsAtDetector]
  unfold saveVerdict at saved
  rw [killed] at saved
  cases key₁Found : verdictKey K w₁ (.killed detector) with
  | none => simp [key₁Found] at saved
  | some key =>
  simp only [key₁Found, Option.map_some, Option.some.injEq] at saved
  subst saved
  have inside := killedKeyHasDetector K w₁ detector key key₁Found
  apply reuseSucceeds
  · show storedKey R K w₂ false (rerun R w₁) = some key
    simp only [storedKey, Bool.false_eq_true, ↓reduceIte]
    rw [killed, killedKeyFollowsPrefix K w₁ w₂ detector ends sameShared sameMutation sameThrough
      sameFacts inside]
    exact key₁Found
  · intro unobserved
    rcases readsChecked with yes | quiet
    · subst yes
      simp at unobserved
    · exact quiet
  · cases observed
    · simp [compileReadsAgree]
    · simpa [compileReadsAgree] using readsAgree

theorem noCoverageReuseRequiresNoTests (R : VerdictRules T α V) (K : KeyParts T P)
    (w : ReuseWorld T P α) (stored : StoredVerdict P V) (verdict : V)
    (reused : reuseVerdict R K w stored = some verdict)
    (noCoverage : R.classify verdict = .noCoverage) : w.tests = [] := by
  obtain ⟨same, key, found, -⟩ := reuseConditions R K w stored verdict reused
  subst same
  by_cases empty : w.tests = []
  · exact empty
  · cases trial : stored.trial <;>
      simp [storedKey, trial, noCoverage, verdictKey, noCoverageKeyNeedsNoTests, empty] at found

omit [DecidableEq P] in
private theorem measureCases (R : VerdictRules T α V) (w : ReuseWorld T P α)
    (recorded : Option T) :
    measure R w recorded = (rerun R w, false) ∨
      ∃ detector, w.trials = true ∧ w.eligible detector = true ∧
        R.classify (trialRun R w detector) = .killed detector ∧
        measure R w recorded = (trialRun R w detector, true) := by
  cases recorded with
  | none => exact Or.inl rfl
  | some detector =>
      by_cases tried : w.trials = true ∧ w.eligible detector = true ∧
          R.classify (trialRun R w detector) = .killed detector
      · refine Or.inr ⟨detector, tried.1, tried.2.1, tried.2.2, ?_⟩
        simp only [measure]
        split
        · rfl
        · contradiction
      · refine Or.inl ?_
        simp only [measure]
        split
        · contradiction
        · rfl

omit [DecidableEq P] in
private theorem normalSaveIsUnmarked (R : VerdictRules T α V) (K : KeyParts T P)
    (w : ReuseWorld T P α) (observed : Bool) (stored : StoredVerdict P V)
    (saved : saveVerdict R K w observed = some stored) : stored.trial = false := by
  unfold saveVerdict at saved
  cases found : verdictKey K w (R.classify (rerun R w)) with
  | none => simp [found] at saved
  | some key =>
      simp only [found, Option.map_some, Option.some.injEq] at saved
      rw [← saved]

omit [DecidableEq T] [DecidableEq P] in
private theorem trialKeyNeedsTrial (K : KeyParts T P) (w : ReuseWorld T P α) (detector : T)
    (needsTrials : trialReuseNeedsTrials = true)
    (needsEligible : trialReuseNeedsEligibleDetector = true)
    (withFacts : trialKeyIncludesDetectorFacts = true)
    (key : P) (found : trialKey K w detector = some key) :
    w.trials = true ∧ w.eligible detector = true ∧ ∃ fact, testFact K w detector = some fact ∧
      K.digest [w.mutation, K.trialMark, K.name detector, fact] = key := by
  unfold trialKey at found
  by_cases off : w.trials = false
  · simp [needsTrials, off] at found
  by_cases ineligible : w.eligible detector = false
  · simp [needsTrials, needsEligible, off, ineligible] at found
  cases factFound : testFact K w detector with
  | none => simp [factFound, off, ineligible] at found
  | some fact =>
      simp [withFacts, factFound, off, ineligible] at found
      exact ⟨by simpa using off, by simpa using ineligible, fact, rfl, found⟩

omit [DecidableEq T] in
private theorem reusedReadsAgree (w₁ w₂ : ReuseWorld T P α) (observed : Bool)
    (needsStaticCheck : unobservedCompileReadsNeedStaticCheck = true)
    (readsCompared : compileReadsCompared = true)
    (compileInputs : Option (List (P × P)))
    (recorded : compileInputs = if observed then some w₁.compileReads else none)
    (staticCheck : w₁.mayRead = false → w₁.compileReads = [])
    (staticCheckFollowsMutation : w₁.mutation = w₂.mutation → w₁.mayRead = w₂.mayRead)
    (unobserved : ¬(unobservedCompileReadsNeedStaticCheck = true ∧ compileInputs = none ∧
      w₂.mayRead = true))
    (unchecked : ¬(compileReadsCompared = true ∧
      compileReadsAgree w₂ (compileInputs.getD []) = false))
    (sameMutation : w₁.mutation = w₂.mutation) :
    ∀ path digest, (path, digest) ∈ w₁.compileReads → w₂.digestOf path = some digest := by
  subst recorded
  intro path digest inside
  cases observed with
  | true =>
      have agree : compileReadsAgree w₂ w₁.compileReads = true := by
        by_cases agreeing : compileReadsAgree w₂ w₁.compileReads = true
        · exact agreeing
        · exact (unchecked ⟨readsCompared, by simpa using agreeing⟩).elim
      simp only [compileReadsAgree, List.all_eq_true, decide_eq_true_eq] at agree
      exact agree (path, digest) inside
  | false =>
      have quiet : w₂.mayRead = false := by
        by_cases loud : w₂.mayRead = true
        · exact (unobserved ⟨needsStaticCheck, by simp, loud⟩).elim
        · simpa using loud
      rw [staticCheck (by rw [staticCheckFollowsMutation sameMutation]; exact quiet)] at inside
      simp at inside

/-- A reused verdict equals the measurement that saved it, run on the current inputs.
A normal verdict equals the normal order, and a trial verdict equals a trial of its detector. -/
theorem reusedVerdictEqualsMeasurement (R : VerdictRules T α V) (K : KeyParts T P)
    (injective : ∀ a b, K.digest a = K.digest b → a = b)
    (nameInjective : ∀ a b, K.name a = K.name b → a = b)
    (w₁ w₂ : ReuseWorld T P α)
    (determined : ∀ test, w₁.shared = w₂.shared → w₁.mutation = w₂.mutation →
      w₁.inputs test = w₂.inputs test →
      (∀ path digest, (path, digest) ∈ w₁.compileReads → w₂.digestOf path = some digest) →
      w₁.observe test = w₂.observe test)
    (staticCheck : w₁.mayRead = false → w₁.compileReads = [])
    (staticCheckFollowsMutation : w₁.mutation = w₂.mutation → w₁.mayRead = w₂.mayRead)
    (recorded : Option T) (observed : Bool) (stored : StoredVerdict P V) (verdict : V)
    (saved : saveMeasured R K w₁ recorded observed = some stored)
    (reused : reuseVerdict R K w₂ stored = some verdict) :
    (stored.trial = false ∧ verdict = rerun R w₂) ∨
      (stored.trial = true ∧ ∃ detector, R.classify verdict = .killed detector ∧
        measure R w₂ (some detector) = (verdict, true)) := by
  rcases measureCases R w₁ recorded with normal | ⟨detector, -, -, killed, tried⟩
  · have plain : saveMeasured R K w₁ recorded observed = saveVerdict R K w₁ observed := by
      simp only [saveMeasured, saveVerdict, normal, Bool.false_and, storedKey,
        Bool.false_eq_true, ↓reduceIte]
    rw [plain] at saved
    exact Or.inl ⟨normalSaveIsUnmarked R K w₁ observed stored saved,
      reusedVerdictEqualsRerun R K injective nameInjective w₁ w₂ determined staticCheck
        staticCheckFollowsMutation observed stored verdict saved reused⟩
  · simp only [saveMeasured, tried, Bool.true_and, trialVerdictsKeepTrialKey, storedKey,
      ↓reduceIte, killed] at saved
    cases key₁Found : trialKey K w₁ detector with
    | none => simp [key₁Found] at saved
    | some key₁ =>
    simp only [key₁Found, Option.map_some, Option.some.injEq] at saved
    obtain ⟨same, key₂, key₂Found, compared, unobserved, unchecked⟩ :=
      reuseConditions R K w₂ stored verdict reused
    rw [← saved] at same key₂Found compared unobserved unchecked
    simp only [storedKey, ↓reduceIte, killed] at key₂Found compared
    have sameKey : key₂ = key₁ := by
      by_cases differ : key₂ = key₁
      · exact differ
      · exact (compared ⟨by simp [reuseComparesKey], differ⟩).elim
    subst sameKey
    have needsTrials : trialReuseNeedsTrials = true := by simp [trialReuseNeedsTrials]
    have needsEligible : trialReuseNeedsEligibleDetector = true := by
      simp [trialReuseNeedsEligibleDetector]
    have withFacts : trialKeyIncludesDetectorFacts = true := by simp [trialKeyIncludesDetectorFacts]
    obtain ⟨-, -, fact₁, fact₁Found, digest₁⟩ :=
      trialKeyNeedsTrial K w₁ detector needsTrials needsEligible withFacts key₂ key₁Found
    obtain ⟨trials₂, eligible₂, fact₂, fact₂Found, digest₂⟩ :=
      trialKeyNeedsTrial K w₂ detector needsTrials needsEligible withFacts key₂ key₂Found
    have sameParts := injective _ _ (digest₁.trans digest₂.symm)
    simp only [List.cons.injEq, and_true] at sameParts
    obtain ⟨sameMutation, -, -, sameFact⟩ := sameParts
    subst sameFact
    obtain ⟨sameShared, sameInputs⟩ := testFactAgree K injective (by simp [factCoversRunInputs])
      w₁ w₂ detector fact₁ fact₁Found fact₂Found
    have sameObservation := determined detector sameShared sameMutation sameInputs
      (reusedReadsAgree w₁ w₂ observed (by simp [unobservedCompileReadsNeedStaticCheck])
        (by simp [compileReadsCompared]) _ rfl staticCheck staticCheckFollowsMutation unobserved
        unchecked sameMutation)
    have sameTrial : trialRun R w₂ detector = trialRun R w₁ detector := by
      simp only [trialRun, observations, List.map_cons, List.map_nil, sameObservation]
    rw [← saved] at reused ⊢
    subst same
    refine Or.inr ⟨rfl, detector, killed, ?_⟩
    have tried₂ : w₂.trials = true ∧ w₂.eligible detector = true ∧
        R.classify (trialRun R w₂ detector) = .killed detector := ⟨trials₂, eligible₂, by rw [sameTrial]; exact killed⟩
    simp only [measure]
    split
    · simp only [sameTrial]
    · contradiction

/-- With trials off, a reused verdict equals a fresh measurement whatever detector the store records. -/
theorem trialsOffReuseEqualsMeasurement (R : VerdictRules T α V) (K : KeyParts T P)
    (injective : ∀ a b, K.digest a = K.digest b → a = b)
    (nameInjective : ∀ a b, K.name a = K.name b → a = b)
    (w₁ w₂ : ReuseWorld T P α)
    (determined : ∀ test, w₁.shared = w₂.shared → w₁.mutation = w₂.mutation →
      w₁.inputs test = w₂.inputs test →
      (∀ path digest, (path, digest) ∈ w₁.compileReads → w₂.digestOf path = some digest) →
      w₁.observe test = w₂.observe test)
    (staticCheck : w₁.mayRead = false → w₁.compileReads = [])
    (staticCheckFollowsMutation : w₁.mutation = w₂.mutation → w₁.mayRead = w₂.mayRead)
    (off : w₂.trials = false) (recorded₁ recorded₂ : Option T) (observed : Bool)
    (stored : StoredVerdict P V) (verdict : V)
    (saved : saveMeasured R K w₁ recorded₁ observed = some stored)
    (reused : reuseVerdict R K w₂ stored = some verdict) :
    verdict = (measure R w₂ recorded₂).1 := by
  have untried : ∀ recorded, measure R w₂ recorded = (rerun R w₂, false) := by
    intro recorded
    cases recorded <;> simp [measure, off]
  rcases reusedVerdictEqualsMeasurement R K injective nameInjective w₁ w₂ determined staticCheck
      staticCheckFollowsMutation recorded₁ observed stored verdict saved reused with
    ⟨-, normal⟩ | ⟨-, detector, -, tried⟩
  · rw [untried, normal]
  · rw [untried] at tried
    simp at tried

end Reuse

def framed (header : Nat → List Char) : List (List Char) → List Char
  | [] => []
  | bytes :: rest => header bytes.length ++ ':' :: (bytes ++ framed header rest)

def frameParts (header : Nat → List Char) (parts : List (List Char)) : List Char :=
  if digestFramesParts then framed header parts else parts.flatten

private theorem separatorSplits (separator : Char) :
    ∀ (header₁ header₂ rest₁ rest₂ : List Char), separator ∉ header₁ → separator ∉ header₂ →
      header₁ ++ separator :: rest₁ = header₂ ++ separator :: rest₂ →
        header₁ = header₂ ∧ rest₁ = rest₂
  | [], [], _, _, _, _, same => by
      simp only [List.nil_append] at same
      exact ⟨rfl, (List.cons.inj same).2⟩
  | [], _ :: _, _, _, _, outside₂, same => by
      simp only [List.nil_append, List.cons_append] at same
      exact (outside₂ (by rw [(List.cons.inj same).1]; exact List.mem_cons_self ..)).elim
  | _ :: _, [], _, _, outside₁, _, same => by
      simp only [List.nil_append, List.cons_append] at same
      exact (outside₁ (by rw [← (List.cons.inj same).1]; exact List.mem_cons_self ..)).elim
  | _ :: header₁, _ :: header₂, rest₁, rest₂, outside₁, outside₂, same => by
      simp only [List.cons_append] at same
      obtain ⟨sameFirst, sameRest⟩ := List.cons.inj same
      obtain ⟨sameHeader, sameTail⟩ := separatorSplits separator header₁ header₂ rest₁ rest₂
        (fun inside => outside₁ (List.mem_cons_of_mem _ inside))
        (fun inside => outside₂ (List.mem_cons_of_mem _ inside)) sameRest
      exact ⟨by rw [sameFirst, sameHeader], sameTail⟩

private theorem framedInjective (header : Nat → List Char) (plain : ∀ n, ':' ∉ header n)
    (distinct : ∀ m n, header m = header n → m = n) :
    ∀ parts₁ parts₂ : List (List Char), framed header parts₁ = framed header parts₂ →
      parts₁ = parts₂
  | [], [], _ => rfl
  | [], _ :: _, same => by simp [framed] at same
  | _ :: _, [], same => by simp [framed] at same
  | bytes₁ :: rest₁, bytes₂ :: rest₂, same => by
      simp only [framed] at same
      obtain ⟨sameHeader, sameTail⟩ := separatorSplits ':' _ _ _ _ (plain _) (plain _) same
      obtain ⟨sameBytes, sameRest⟩ := List.append_inj sameTail (distinct _ _ sameHeader)
      rw [sameBytes, framedInjective header plain distinct rest₁ rest₂ sameRest]

theorem partDigestIsInjective (header : Nat → List Char) (plain : ∀ n, ':' ∉ header n)
    (distinct : ∀ m n, header m = header n → m = n) (parts₁ parts₂ : List (List Char))
    (same : frameParts header parts₁ = frameParts header parts₂) : parts₁ = parts₂ := by
  simp only [frameParts, digestFramesParts, ↓reduceIte] at same
  exact framedInjective header plain distinct parts₁ parts₂ same

theorem reuseShapeIsSourceBound : CacheVerificationRules.reuseShapeMatchesModel = true := by
  simp [CacheVerificationRules.reuseShapeMatchesModel]

end CacheVerification
