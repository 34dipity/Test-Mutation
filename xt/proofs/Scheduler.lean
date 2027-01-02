/-!
# The scheduler of the measurement

`Test::Mutation::Scheduler` decides which task starts next and what the end of a test run means.
This model is its specification, and `SchedulerTable.lean` prints the table that binds the Perl code to it.
-/

namespace Scheduler

/-- How a run of a test ended. -/
inductive Result where
  | pass
  | fail
  | timeout
  | overflow
  deriving DecidableEq, Repr

/-- A task that waits for a free process: a run of a test, or a compilation when `test` is none.
`alone` says that the run repeats an overlapped failure beside no other run of its test. -/
structure Ticket where
  number : Nat
  test : Option Nat
  alone : Bool
  deriving DecidableEq, Repr

/-- A test that runs, and whether another run of its test overlapped it. -/
structure Run where
  number : Nat
  test : Nat
  alone : Bool
  overlapped : Bool
  deriving DecidableEq, Repr

/-- `issued` is the number of the next ticket, and `apart` holds each test that conflicted with itself. -/
structure State where
  issued : Nat
  ready : List Ticket
  running : List Run
  apart : List Nat
  deriving DecidableEq, Repr

def start : State := ⟨0, [], [], []⟩

/-- Each rule is one decision of the scheduler, and the production code follows every one. -/
structure Rules where
  /-- A run waits while a repeat of its test waits or runs. -/
  yieldsToRepeat : Bool
  /-- A repeat waits until no other run of its test is left. -/
  repeatRunsAlone : Bool
  /-- A test that conflicted with itself never overlaps itself again. -/
  keepsApart : Bool
  /-- The schedule of the project decides which tests may overlap. -/
  followsProject : Bool
  /-- A start marks each other run of its test. -/
  marksOthers : Bool
  /-- A run that starts beside another run of its test is marked. -/
  marksItself : Bool
  /-- A failure asks for a repeat only when another run of its test overlapped it. -/
  repeatsOverlappedOnly : Bool
  /-- An overlapped timeout asks for a repeat as a failure does. -/
  repeatsTimeout : Bool
  /-- An overlapped run that exceeds its output limit keeps that result. -/
  recordsOverflow : Bool
  /-- A repeat records its own failure instead of asking for another repeat. -/
  repeatsOnce : Bool
  /-- A repeat that passes shows a conflict. -/
  findsConflict : Bool
  /-- A job whose first test is idle starts before a job whose first test is busy. -/
  prefersIdle : Bool
  /-- The jobs of the line start in the order of the inventory. -/
  servesInOrder : Bool
  /-- A job starts beside its own first test only after the scheduler drew the whole inventory. -/
  drawsBeforeItOverlaps : Bool
  deriving DecidableEq, Repr

def everyRule : Rules :=
  ⟨true, true, true, true, true, true, true, true, true, true, true, true, true, true⟩

/-- The scheduler takes a task and gives it the next number. -/
def offer (s : State) (test : Option Nat) (alone : Bool) : State :=
  { s with issued := s.issued + 1, ready := s.ready ++ [⟨s.issued, test, alone⟩] }

/-- Whether a ticket may start beside the tests that run. -/
def mayStart (r : Rules) (beside : Nat → Nat → Bool) (s : State) (t : Ticket) : Bool :=
  match t.test with
  | none => true
  | some test =>
    let others := s.running.filter (·.test == test)
    let repeats := s.ready.any (fun u => u.alone && u.test == some test) || others.any (·.alone)
    !(r.yieldsToRepeat && repeats && !t.alone) &&
      !((r.repeatRunsAlone && t.alone || r.keepsApart && s.apart.contains test) && !others.isEmpty) &&
      (!r.followsProject || s.running.all fun run => beside test run.test)

def marked (r : Rules) (test : Nat) (run : Run) : Run :=
  if r.marksOthers && run.test == test then { run with overlapped := true } else run

def begun (r : Rules) (s : State) (t : Ticket) (test : Nat) : List Run :=
  s.running.map (marked r test) ++ [⟨t.number, test, t.alone, r.marksItself && s.running.any (·.test == test)⟩]

/-- The first ticket that may start, with the state after its start. -/
def take (r : Rules) (beside : Nat → Nat → Bool) (s : State) : Option (Ticket × State) :=
  (s.ready.find? (mayStart r beside s)).map fun t =>
    let waiting := s.ready.eraseP (mayStart r beside s)
    (t, match t.test with
      | none => { s with ready := waiting }
      | some test => { s with ready := waiting, running := begun r s t test })

/-- What the end of a run means for the job of that run. -/
inductive Action where
  | record
  | again
  | conflict
  deriving DecidableEq, Repr

def actionOf (r : Rules) (run : Run) (result : Result) : Action :=
  let repeats := match result with
    | .pass => false
    | .fail => true
    | .timeout => r.repeatsTimeout
    | .overflow => !r.recordsOverflow
  if run.alone then
    if result = .pass then (if r.findsConflict then .conflict else .record)
    else if r.repeatsOnce then .record else .again
  else if (run.overlapped || !r.repeatsOverlappedOnly) && repeats then .again
  else .record

/-- The run of a number leaves the running tests, and a conflict keeps its test apart.
A compilation never enters the running tests, so its end records its result and leaves the state. -/
def ended (r : Rules) (s : State) (number : Nat) (result : Result) : Action × State :=
  match s.running.find? (·.number == number) with
  | none => (.record, s)
  | some run =>
    let action := actionOf r run result
    (action,
      { s with
        running := s.running.eraseP (·.number == number),
        apart := if action = .conflict then s.apart ++ [run.test] else s.apart })

/-! ## The choice of the next job -/

/-- Whether a run of a test could start now beside the tests that run, and beside no run of the same test. -/
def idle (beside : Nat → Nat → Bool) (s : State) (test : Nat) : Bool :=
  s.running.all fun run => run.test != test && beside test run.test

/-- A job of the measurement: its place in the inventory and its first test, or none for a job without a test. -/
structure Job where
  place : Nat
  test : Option Nat
  deriving DecidableEq, Repr

/-- The job that starts, the line of the drawn jobs that wait, and the rest of the inventory. -/
structure Turn where
  job : Option Job
  line : List Job
  inventory : List Job
  deriving DecidableEq, Repr

def startsNow (r : Rules) (idle : Nat → Bool) (job : Job) : Bool := !r.prefersIdle || job.test.all idle

/-- The next job is the first one of the line that may start now, and then the first one of the inventory.
Without such a job, the first of all starts beside a test that runs. -/
def turn (r : Rules) (idle : Nat → Bool) (line inventory : List Job) : Turn :=
  let now := startsNow r idle
  let line := if r.servesInOrder then line else line.reverse
  match line.find? now with
  | some job => ⟨some job, line.eraseP now, inventory⟩
  | none =>
    if !r.drawsBeforeItOverlaps && !line.isEmpty then ⟨line.head?, line.tail, inventory⟩
    else match inventory.find? now with
      | some job => ⟨some job, line ++ inventory.takeWhile (!now ·), (inventory.dropWhile (!now ·)).tail⟩
      | none => ⟨(line ++ inventory).head?, (line ++ inventory).tail, []⟩

/-! ## The properties -/

/-- A scheduler with no running test starts one of its tickets. -/
theorem idleSchedulerStartsATask (beside : Nat → Nat → Bool) (s : State) (quiet : s.running = [])
    (nonempty : s.ready ≠ []) : (take everyRule beside s).isSome := by
  rw [take, Option.isSome_map, List.find?_isSome]
  obtain ⟨first, rest, shape⟩ := List.exists_cons_of_ne_nil nonempty
  cases found : first.test with
  | none => exact ⟨first, by simp [shape], by simp [mayStart, found]⟩
  | some test =>
    by_cases pending : s.ready.any (fun u => u.alone && u.test == some test) = true
    · obtain ⟨repeated, member, alone⟩ := List.any_eq_true.mp pending
      simp only [Bool.and_eq_true, beq_iff_eq] at alone
      exact ⟨repeated, member, by simp [mayStart, alone, quiet]⟩
    · simp only [Bool.not_eq_true] at pending
      exact ⟨first, by simp [shape], by simp [mayStart, found, quiet, pending]⟩

private theorem foundLeavesTheRest {α : Type} {p : α → Bool} {x : α} :
    ∀ {l : List α}, l.find? p = some x → (x :: l.eraseP p).Perm l
  | [], found => by simp at found
  | first :: later, found => by
    by_cases now : p first = true
    · simp only [List.find?_cons, now, Option.some.injEq] at found
      subst found
      simp [now]
    · simp only [List.find?_cons, now] at found
      simp only [List.eraseP_cons, now]
      exact (List.Perm.swap first x _).trans ((foundLeavesTheRest found).cons first)

/-- Each start takes one ticket and keeps the others. -/
theorem everyTicketStartsOnce (r : Rules) (beside : Nat → Nat → Bool) (s after : State) (t : Ticket)
    (taken : take r beside s = some (t, after)) : (t :: after.ready).Perm s.ready := by
  unfold take at taken
  simp only [Option.map_eq_some_iff, Prod.mk.injEq] at taken
  obtain ⟨ticket, found, same, state⟩ := taken
  subst same
  cases kind : ticket.test <;> rw [kind] at state <;> subst state <;> exact foundLeavesTheRest found

/-- One step of the scheduler: a caller offers a task, a ticket starts, or a run ends. -/
inductive Step (beside : Nat → Nat → Bool) : State → State → Prop where
  | offer (s : State) (test : Option Nat) (alone : Bool) : Step beside s (offer s test alone)
  | take (s after : State) (t : Ticket) : take everyRule beside s = some (t, after) → Step beside s after
  | ended (s : State) (number : Nat) (result : Result) : Step beside s (ended everyRule s number result).2

/-- The states that the scheduler reaches from a state. -/
inductive Path (beside : Nat → Nat → Bool) (from_ : State) : State → Prop where
  | here : Path beside from_ from_
  | next (s after : State) : Path beside from_ s → Step beside s after → Path beside from_ after

/-- Two runs of one test carry the mark of an overlap, and neither of them is a repeat. -/
def OverlapIsMarked (s : State) : Prop :=
  ∀ a ∈ s.running, ∀ b ∈ s.running, a.number ≠ b.number → a.test = b.test →
    a.overlapped = true ∧ a.alone = false

/-- A test that conflicted with itself has at most one run. -/
def ApartRunsSingly (s : State) : Prop :=
  ∀ a ∈ s.running, ∀ b ∈ s.running, a.test ∈ s.apart → a.test = b.test → a.number = b.number

def numbers (s : State) : List Nat := s.ready.map (·.number) ++ s.running.map (·.number)

/-- Each number names one ticket or one run, and the next number is free. -/
def NumbersAreUnique (s : State) : Prop := (numbers s).Nodup ∧ ∀ n ∈ numbers s, n < s.issued

structure Sound (s : State) : Prop where
  unique : NumbersAreUnique s
  marked : OverlapIsMarked s
  apart : ApartRunsSingly s

private theorem markedNumber (r : Rules) (test : Nat) (run : Run) : (marked r test run).number = run.number := by
  unfold marked; split <;> rfl

private theorem markedTest (r : Rules) (test : Nat) (run : Run) : (marked r test run).test = run.test := by
  unfold marked; split <;> rfl

private theorem markedAlone (r : Rules) (test : Nat) (run : Run) : (marked r test run).alone = run.alone := by
  unfold marked; split <;> rfl

private theorem markedKeepsTheMark (r : Rules) (test : Nat) (run : Run) (h : run.overlapped = true) :
    (marked r test run).overlapped = true := by
  unfold marked; split <;> simp [h]

private theorem runOfBegun {r : Rules} {s : State} {t : Ticket} {test : Nat} {run : Run}
    (h : run ∈ begun r s t test) :
    (∃ old ∈ s.running, run = marked r test old) ∨
      run = ⟨t.number, test, t.alone, r.marksItself && s.running.any (·.test == test)⟩ := by
  simp only [begun, List.mem_append, List.mem_map, List.mem_singleton] at h
  rcases h with ⟨old, member, same⟩ | h
  · exact .inl ⟨old, member, same.symm⟩
  · exact .inr h

private theorem takenTicket {r : Rules} {beside : Nat → Nat → Bool} {s after : State} {t : Ticket}
    (taken : take r beside s = some (t, after)) :
    t ∈ s.ready ∧ mayStart r beside s t = true ∧ after.issued = s.issued ∧ after.apart = s.apart ∧
      (∀ u ∈ after.ready, u ∈ s.ready) ∧
      after.running = (match t.test with | none => s.running | some test => begun r s t test) := by
  unfold take at taken
  simp only [Option.map_eq_some_iff, Prod.mk.injEq] at taken
  obtain ⟨ticket, found, same, state⟩ := taken
  subst same
  refine ⟨List.mem_of_find?_eq_some found, List.find?_some found, ?_⟩
  cases kind : ticket.test <;> rw [kind] at state <;> subst state <;>
    exact ⟨rfl, rfl, fun u h => List.mem_of_mem_eraseP h, rfl⟩

private theorem endedRun (r : Rules) (s : State) (number : Nat) (result : Result) :
    ended r s number result = (.record, s) ∧ (∀ run ∈ s.running, run.number ≠ number) ∨
      ∃ run ∈ s.running, run.number = number ∧ ended r s number result =
        (actionOf r run result,
          { s with
            running := s.running.eraseP (·.number == number),
            apart := if actionOf r run result = .conflict then s.apart ++ [run.test] else s.apart }) := by
  unfold ended
  cases found : s.running.find? (·.number == number) with
  | none => exact .inl ⟨rfl, fun run member same => by simpa [same] using List.find?_eq_none.mp found run member⟩
  | some run => exact .inr ⟨run, List.mem_of_find?_eq_some found, by simpa using List.find?_some found, rfl⟩

/-- A test starts beside another run of itself only when neither is a repeat and the test never conflicted. -/
private theorem startBesideItself {beside : Nat → Nat → Bool} {s : State} {t : Ticket} {test : Nat} {old : Run}
    (kind : t.test = some test) (allowed : mayStart everyRule beside s t = true) (member : old ∈ s.running)
    (same : old.test = test) : t.alone = false ∧ old.alone = false ∧ test ∉ s.apart := by
  have other : old ∈ s.running.filter (·.test == test) := by simp [member, same]
  have filled : (s.running.filter (·.test == test)).isEmpty = false := by
    cases shape : s.running.filter (·.test == test) with
    | nil => rw [shape] at other; cases other
    | cons => rfl
  simp only [mayStart, kind, everyRule, filled, Bool.true_and, Bool.not_false, Bool.and_true, Bool.and_eq_true,
    Bool.not_eq_true', Bool.or_eq_false_iff] at allowed
  obtain ⟨⟨noRepeat, notAlone, notApart⟩, _⟩ := allowed
  refine ⟨notAlone, ?_, by simpa using notApart⟩
  rw [notAlone] at noRepeat
  simp only [Bool.not_false, Bool.and_true, Bool.or_eq_false_iff] at noRepeat
  have quiet := List.any_eq_false.mp noRepeat.2 old other
  simpa using quiet

private theorem takeKeepsSound {beside : Nat → Nat → Bool} {s after : State} {t : Ticket} (sound : Sound s)
    (taken : take everyRule beside s = some (t, after)) : Sound after := by
  obtain ⟨member, allowed, issued, apart, waiting, running⟩ := takenTicket taken
  have conserved := (everyTicketStartsOnce everyRule beside s after t taken).map (·.number)
  simp only [List.map_cons] at conserved
  cases kind : t.test with
  | none =>
    rw [kind] at running
    refine ⟨⟨?_, ?_⟩, ?_, ?_⟩
    · have all := sound.unique.1
      unfold numbers at all ⊢
      rw [running]
      have moved := (conserved.append_right (s.running.map (·.number))).nodup_iff.mpr all
      simpa using (List.nodup_cons.mp moved).2
    · intro n h
      rw [issued]
      apply sound.unique.2 n
      unfold numbers at h ⊢
      rw [running] at h
      rw [List.mem_append] at h ⊢
      rcases h with h | h
      · obtain ⟨u, hu, same⟩ := List.mem_map.mp h
        exact .inl (List.mem_map.mpr ⟨u, waiting u hu, same⟩)
      · exact .inr h
    · intro a ha b hb
      rw [running] at ha hb
      exact sound.marked a ha b hb
    · intro a ha b hb
      rw [running] at ha hb
      rw [apart]
      exact sound.apart a ha b hb
  | some test =>
    rw [kind] at running
    have begunNumbers : after.running.map (·.number) = s.running.map (·.number) ++ [t.number] := by
      rw [running]
      simp only [begun, List.map_append, List.map_map, List.map_cons, List.map_nil]
      congr 1
      exact List.map_congr_left fun run _ => markedNumber everyRule test run
    have rearranged : (numbers after).Perm (numbers s) := by
      unfold numbers
      rw [begunNumbers, ← List.append_assoc]
      refine List.perm_append_comm.trans ?_
      simp only [List.singleton_append]
      exact conserved.append_right _
    refine ⟨⟨rearranged.nodup_iff.mpr sound.unique.1, ?_⟩, ?_, ?_⟩
    · intro n h
      rw [issued]
      exact sound.unique.2 n (rearranged.mem_iff.mp h)
    · intro a ha b hb different same
      rw [running] at ha hb
      rcases runOfBegun ha with ⟨a₀, ma, rfl⟩ | rfl <;> rcases runOfBegun hb with ⟨b₀, mb, rfl⟩ | rfl
      · rw [markedNumber, markedNumber] at different
        rw [markedTest, markedTest] at same
        have old := sound.marked a₀ ma b₀ mb different same
        exact ⟨markedKeepsTheMark _ _ _ old.1, by rw [markedAlone]; exact old.2⟩
      · rw [markedTest] at same
        have facts := startBesideItself kind allowed ma same
        refine ⟨?_, by rw [markedAlone]; exact facts.2.1⟩
        simp [marked, everyRule, same]
      · rw [markedTest] at same
        have facts := startBesideItself kind allowed mb same.symm
        refine ⟨?_, facts.1⟩
        simp only [everyRule, Bool.true_and]
        exact List.any_eq_true.mpr ⟨b₀, mb, by simp [same.symm]⟩
      · exact absurd rfl different
    · intro a ha b hb kept same
      rw [running] at ha hb
      rw [apart] at kept
      rcases runOfBegun ha with ⟨a₀, ma, rfl⟩ | rfl <;> rcases runOfBegun hb with ⟨b₀, mb, rfl⟩ | rfl
      · rw [markedNumber, markedNumber]
        rw [markedTest] at kept
        rw [markedTest, markedTest] at same
        exact sound.apart a₀ ma b₀ mb kept same
      · rw [markedTest] at same kept
        have same : a₀.test = test := same
        exact absurd (same ▸ kept) (startBesideItself kind allowed ma same).2.2
      · rw [markedTest] at same
        exact absurd kept (startBesideItself kind allowed mb same.symm).2.2
      · rfl

private theorem endKeepsSound {s : State} (sound : Sound s) (number : Nat) (result : Result) :
    Sound (ended everyRule s number result).2 := by
  rcases endedRun everyRule s number result with ⟨same, _⟩ | ⟨run, member, _, same⟩ <;> rw [same]
  · exact sound
  have kept : ∀ a ∈ s.running.eraseP (·.number == number), a ∈ s.running := fun a ha => List.mem_of_mem_eraseP ha
  have fewer : (s.ready.map (·.number) ++ (s.running.eraseP (·.number == number)).map (·.number)).Sublist
      (numbers s) := (List.Sublist.refl _).append (List.eraseP_sublist.map _)
  refine ⟨⟨sound.unique.1.sublist fewer, fun n hn => sound.unique.2 n (fewer.subset hn)⟩, ?_, ?_⟩
  · intro a ha b hb
    exact sound.marked a (kept a ha) b (kept b hb)
  · intro a ha b hb listed same
    dsimp only at ha hb listed
    split at listed
    · next conflict =>
      rw [List.mem_append, List.mem_singleton] at listed
      rcases listed with listed | listed
      · exact sound.apart a (kept a ha) b (kept b hb) listed same
      · have alone : run.alone = true := by
          cases one : run.alone with
          | true => rfl
          | false =>
            cases over : run.overlapped <;> cases result <;> simp [actionOf, everyRule, one, over] at conflict
        have numberOf : ∀ other ∈ s.running, other.test = run.test → other.number = run.number := by
          intro other ho equal
          by_cases different : run.number = other.number
          · exact different.symm
          · have marks := sound.marked run member other ho different equal.symm
            rw [alone] at marks
            exact absurd marks.2 (by decide)
        rw [numberOf a (kept a ha) listed, numberOf b (kept b hb) (same ▸ listed)]
    · exact sound.apart a (kept a ha) b (kept b hb) listed same

private theorem offerKeepsSound {s : State} (sound : Sound s) (test : Option Nat) (alone : Bool) :
    Sound (offer s test alone) := by
  have moved : (numbers (offer s test alone)).Perm (s.issued :: numbers s) := by
    unfold numbers offer
    simp only [List.map_append, List.map_cons, List.map_nil, List.append_assoc]
    exact List.perm_middle
  refine ⟨⟨moved.nodup_iff.mpr (List.nodup_cons.mpr ⟨?_, sound.unique.1⟩), ?_⟩, sound.marked, sound.apart⟩
  · intro h
    exact Nat.lt_irrefl _ (sound.unique.2 _ h)
  · intro n h
    rcases List.mem_cons.mp (moved.mem_iff.mp h) with rfl | h
    · exact Nat.lt_succ_self _
    · exact Nat.lt_succ_of_lt (sound.unique.2 n h)

theorem stepKeepsSound {beside : Nat → Nat → Bool} {s after : State} (sound : Sound s)
    (step : Step beside s after) : Sound after := by
  cases step with
  | offer test alone => exact offerKeepsSound sound test alone
  | take _ t taken => exact takeKeepsSound sound taken
  | ended number result => exact endKeepsSound sound number result

theorem pathKeepsSound {beside : Nat → Nat → Bool} {s after : State} (sound : Sound s)
    (path : Path beside s after) : Sound after := by
  induction path with
  | here => exact sound
  | next _ _ _ step ih => exact stepKeepsSound ih step

theorem startIsSound : Sound start :=
  ⟨⟨by simp [numbers, start], by simp [numbers, start]⟩, by simp [OverlapIsMarked, start],
    by simp [ApartRunsSingly, start]⟩

private theorem numberNamesOneRun : ∀ (runs : List Run), (runs.map (·.number)).Nodup →
    ∀ a ∈ runs, ∀ b ∈ runs, a.number = b.number → a = b
  | [], _, _, h, _, _, _ => by cases h
  | first :: rest, unique, a, ha, b, hb, same => by
    rw [List.map_cons, List.nodup_cons] at unique
    rcases List.mem_cons.mp ha with rfl | inA <;> rcases List.mem_cons.mp hb with rfl | inB
    · rfl
    · exact (unique.1 (List.mem_map.mpr ⟨b, inB, same.symm⟩)).elim
    · exact (unique.1 (List.mem_map.mpr ⟨a, inA, same⟩)).elim
    · exact numberNamesOneRun rest unique.2 a inA b inB same

/-- A run keeps its test and its mark for as long as it runs. -/
private theorem runKeepsItsMark {beside : Nat → Nat → Bool} {s after : State} (sound : Sound s)
    (path : Path beside s after) :
    s.issued ≤ after.issued ∧ (∀ t ∈ after.ready, t.number < s.issued → t ∈ s.ready) ∧
      ∀ run ∈ s.running, ∀ later ∈ after.running, later.number = run.number →
        later.test = run.test ∧ later.alone = run.alone ∧ (run.overlapped = true → later.overlapped = true) := by
  induction path with
  | here =>
    refine ⟨Nat.le_refl _, fun _ h _ => h, ?_⟩
    intro run member later hl same
    have unique := (List.nodup_append.mp sound.unique.1).2.1
    have equal := numberNamesOneRun _ unique later hl run member same
    subst equal
    exact ⟨rfl, rfl, id⟩
  | next middle _ _ step ih =>
    obtain ⟨grows, origin, keeps⟩ := ih
    cases step with
    | offer test alone =>
      refine ⟨Nat.le_succ_of_le grows, ?_, keeps⟩
      intro t h small
      simp only [offer, List.mem_append, List.mem_singleton] at h
      rcases h with h | rfl
      · exact origin t h small
      · exact absurd small (Nat.not_lt.mpr grows)
    | take _ t taken =>
      obtain ⟨member, _, issued, _, waiting, running⟩ := takenTicket taken
      refine ⟨issued ▸ grows, fun u h small => origin u (waiting u h) small, ?_⟩
      intro run hr later hl same
      rw [running] at hl
      cases kind : t.test with
      | none => rw [kind] at hl; exact keeps run hr later hl same
      | some test =>
        rw [kind] at hl
        rcases runOfBegun hl with ⟨old, mo, rfl⟩ | rfl
        · rw [markedNumber] at same
          have facts := keeps run hr old mo same
          rw [markedTest, markedAlone]
          exact ⟨facts.1, facts.2.1, fun h => markedKeepsTheMark _ _ _ (facts.2.2 h)⟩
        · have known : run.number ∈ s.running.map (·.number) := List.mem_map.mpr ⟨run, hr, rfl⟩
          have small := sound.unique.2 run.number (List.mem_append.mpr (.inr known))
          have early := origin t member (show t.number < s.issued from (show t.number = run.number from same) ▸ small)
          have both : run.number ∈ s.ready.map (·.number) := List.mem_map.mpr ⟨t, early, same⟩
          exact absurd rfl ((List.nodup_append.mp sound.unique.1).2.2 _ both _ known)
    | ended number result =>
      rcases endedRun everyRule middle number result with ⟨same, _⟩ | ⟨_, _, _, same⟩ <;> rw [same]
      · exact ⟨grows, origin, keeps⟩
      · exact ⟨grows, origin, fun run hr later hl number => keeps run hr later (List.mem_of_mem_eraseP hl) number⟩

/-- A failure or a timeout that a job records comes from a run that no other run of its test ever overlapped.
`moment` is any state between the start and the end of that run. -/
theorem recordedFailureRanAlone {beside : Nat → Nat → Bool} {moment last : State} {run : Run} {result : Result}
    (reached : Path beside start moment) (runs : run ∈ moment.running) (path : Path beside moment last)
    (stillRuns : ∃ later ∈ last.running, later.number = run.number) (failed : result = .fail ∨ result = .timeout)
    (records : (ended everyRule last run.number result).1 = .record) :
    ∀ other ∈ moment.running, other.number ≠ run.number → other.test ≠ run.test := by
  have sound := pathKeepsSound startIsSound reached
  obtain ⟨later, member, number, kind⟩ : ∃ later ∈ last.running, later.number = run.number ∧
      actionOf everyRule later result = .record := by
    rcases endedRun everyRule last run.number result with ⟨_, none⟩ | ⟨later, member, number, same⟩
    · obtain ⟨later, member, number⟩ := stillRuns
      exact absurd number (none later member)
    · rw [same] at records
      exact ⟨later, member, number, records⟩
  obtain ⟨_, alone, mark⟩ := (runKeepsItsMark sound path).2.2 run runs later member number
  intro other ho different same
  have facts := sound.marked run runs other ho (Ne.symm different) same.symm
  have marked := mark facts.1
  rw [facts.2] at alone
  rcases failed with rfl | rfl <;> simp [actionOf, everyRule, alone, marked] at kind

/-- After a conflict, a test never overlaps itself again. -/
theorem conflictingTestRunsSingly {beside : Nat → Nat → Bool} {s : State} (reached : Path beside start s)
    (a b : Run) (ha : a ∈ s.running) (hb : b ∈ s.running) (kept : a.test ∈ s.apart) (same : a.test = b.test) :
    a.number = b.number :=
  (pathKeepsSound startIsSound reached).apart a ha b hb kept same

/-- A repeat never asks for another repeat. -/
theorem repeatEndsItsJobStep (run : Run) (result : Result) (alone : run.alone = true) :
    actionOf everyRule run result ≠ .again := by
  cases result <;> simp [actionOf, everyRule, alone]

private theorem drawnUntilFound {p : Job → Bool} {job : Job} :
    ∀ {l : List Job}, l.find? p = some job → l.dropWhile (!p ·) = job :: (l.dropWhile (!p ·)).tail
  | [], found => by simp at found
  | first :: later, found => by
    by_cases now : p first = true
    · simp only [List.find?_cons, now, Option.some.injEq] at found
      subst found
      simp [now]
    · simp only [List.find?_cons, now] at found
      simp only [List.dropWhile_cons, now]
      simpa using drawnUntilFound found

private theorem headAndTail {α : Type} (l : List α) : l.head?.toList ++ l.tail = l := by cases l <;> rfl

/-- Each job leaves the inventory once, and then it starts or waits. -/
theorem turnKeepsEachJob (r : Rules) (idle : Nat → Bool) (line inventory : List Job) :
    let after := turn r idle line inventory
    (after.job.toList ++ after.line ++ after.inventory).Perm (line ++ inventory) := by
  have served : (if r.servesInOrder then line else line.reverse).Perm line := by
    split
    · exact List.Perm.refl _
    · exact List.reverse_perm line
  refine List.Perm.trans ?_ (served.append_right inventory)
  unfold turn
  generalize (if r.servesInOrder then line else line.reverse) = queue
  dsimp only
  split
  · next job found => exact (foundLeavesTheRest found).append_right inventory
  · split
    · rw [headAndTail]
    · split
      · next job found =>
        have whole : inventory.takeWhile (fun j => !startsNow r idle j) ++
            job :: (inventory.dropWhile (fun j => !startsNow r idle j)).tail = inventory := by
          rw [← drawnUntilFound found]
          exact List.takeWhile_append_dropWhile
        have moved : (job :: (queue ++ inventory.takeWhile (fun j => !startsNow r idle j) ++
            (inventory.dropWhile (fun j => !startsNow r idle j)).tail)).Perm
            (queue ++ inventory.takeWhile (fun j => !startsNow r idle j) ++
              job :: (inventory.dropWhile (fun j => !startsNow r idle j)).tail) := List.perm_middle.symm
        rw [List.append_assoc queue _ (job :: _), whole] at moved
        exact moved
      · rw [headAndTail, List.append_nil]

/-- A job starts for as long as one is left. -/
theorem turnEndsWithTheLastJob (r : Rules) (idle : Nat → Bool) (line inventory : List Job) :
    (turn r idle line inventory).job = none → line ++ inventory = [] := by
  intro none
  have kept := turnKeepsEachJob r idle line inventory
  unfold turn at none kept
  generalize shape : (if r.servesInOrder then line else line.reverse) = queue at none kept
  dsimp only at none kept
  have empty : queue ++ inventory = [] := by
    split at none
    · cases none
    · split at none
      · next guard =>
        cases queue with
        | nil => simp at guard
        | cons => cases none
      · split at none
        · cases none
        · simpa using none
  simp only [List.append_eq_nil_iff] at empty ⊢
  refine ⟨?_, empty.2⟩
  have := empty.1
  subst this
  split at shape
  · exact shape
  · simpa using shape

/-- A job starts beside its own first test only when the first test of every other job is busy too. -/
theorem overlapIsTheLastResort (idle : Nat → Bool) (line inventory : List Job) (job : Job)
    (starts : (turn everyRule idle line inventory).job = some job) (busy : job.test.all idle = false) :
    ∀ other ∈ line ++ inventory, other.test.all idle = false := by
  have now : ∀ j, startsNow everyRule idle j = j.test.all idle := fun _ => rfl
  have waits : ∀ {jobs : List Job}, jobs.find? (startsNow everyRule idle) = none → ∀ other ∈ jobs,
      other.test.all idle = false := fun none other member => by
    simpa [now] using List.find?_eq_none.mp none other member
  have never : ∀ {jobs : List Job}, jobs.find? (startsNow everyRule idle) ≠ some job := fun found => by
    simpa [now, busy] using List.find?_some found
  have shape : (turn everyRule idle line inventory).job =
      match line.find? (startsNow everyRule idle) with
      | some first => some first
      | none => match inventory.find? (startsNow everyRule idle) with
        | some first => some first
        | none => (line ++ inventory).head? := by
    unfold turn
    simp only [show everyRule.servesInOrder = true from rfl, show everyRule.drawsBeforeItOverlaps = true from rfl,
      ite_true, Bool.not_true, Bool.false_and, Bool.false_eq_true, ite_false]
    split
    · rfl
    · split <;> rfl
  rw [shape] at starts
  split at starts
  · next first found => exact absurd (found.trans starts) never
  · next quiet =>
    split at starts
    · next first found => exact absurd (found.trans starts) never
    · next still =>
      intro other member
      rcases List.mem_append.mp member with member | member
      · exact waits quiet other member
      · exact waits still other member

end Scheduler
