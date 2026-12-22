import JobProgressRules

namespace JobProgress

/-- One job of `_execute_jobs` between two of its tasks.
`remaining` counts the covering tests that the job has not recorded.
Each other field says that a repeat of the job is still open. -/
structure Job where
  detector : Bool
  confirm : Bool
  testing : Bool
  remaining : Nat
  control : Bool
  read : Bool
  checks : Nat
  isolation : Bool
  code : Nat
  retry : Bool
  deriving DecidableEq, Repr

/-- A task that a job issues when its previous task ends.
`isolate` repeats an overlapped failure alone, `control` repeats a test from its verified tree,
`readCheck` repeats a test that failed before it loaded the target, and `syntaxCheck` checks a source with `-c`.
`next` runs the next covering test, `confirm` measures a named mutant again, and `discard` drops a failed detector trial.
`code` compiles the original or the mutant to compare their code, and `retry` compiles the original again with its imports. -/
inductive Edge where
  | isolate
  | control
  | readCheck
  | syntaxCheck
  | next
  | confirm
  | discard
  | code
  | retry
  deriving DecidableEq, Repr

/-- Each rule says that an edge of the runner spends the repeat that allows it. -/
structure Rules where
  isolate : Bool
  control : Bool
  readCheck : Bool
  syntaxCheck : Bool
  next : Bool
  confirm : Bool
  discard : Bool
  code : Bool
  retry : Bool
  deriving DecidableEq, Repr

def everyRule : Rules := ⟨true, true, true, true, true, true, true, true, true⟩

/-- A job as `_measurement_jobs` and `_discard_detector` create it, when `_start_job` has issued its first task.
Every repeat is open: a job without tests starts with a compilation, and the result of that task may ask for the retry.
A job with tests starts with a test, so the open retry admits more runs than the runner takes. -/
def fresh (explicit : Bool) (tests : Nat) (detector : Bool) : Job :=
  ⟨detector, explicit, true, tests, true, true, 2, true, 2, true⟩

/-- The job after it issues the task of an edge, or nothing when the job can't take that edge.
A false rule leaves the repeat of its edge open. -/
def step (r : Rules) (explicit : Bool) (tests : Nat) (j : Job) : Edge → Option Job
  | .isolate => if j.testing && j.isolation then some { j with isolation := !r.isolate } else none
  | .control =>
    if j.testing && j.control then some { j with control := !r.control, read := true, isolation := true } else none
  | .readCheck => if j.testing && j.read then some { j with read := !r.readCheck, isolation := true } else none
  | .syntaxCheck =>
    if j.testing && 0 < j.checks then
      some { j with checks := if r.syntaxCheck then j.checks - 1 else j.checks, retry := true }
    else none
  | .next =>
    if j.testing && 0 < j.remaining then
      some { j with remaining := if r.next then j.remaining - 1 else j.remaining,
                    control := true, read := true, isolation := true }
    else none
  | .confirm =>
    if j.testing && j.confirm then
      some { j with confirm := !r.confirm, remaining := tests, control := true, read := true, isolation := true }
    else none
  | .discard => if j.detector then some (fresh explicit tests !r.discard) else none
  | .code =>
    if 0 < j.code then some { j with testing := false, code := if r.code then j.code - 1 else j.code, retry := true }
    else none
  | .retry => if j.retry then some { j with retry := !r.retry } else none

/-- The edges that a job takes one after another. -/
inductive Runs (r : Rules) (explicit : Bool) (tests : Nat) : Job → List Edge → Prop where
  | done (job : Job) : Runs r explicit tests job []
  | take (job after : Job) (e : Edge) (es : List Edge) :
    step r explicit tests job e = some after → Runs r explicit tests after es → Runs r explicit tests job (e :: es)

def Bounded (tests : Nat) (j : Job) : Prop := j.remaining ≤ tests ∧ j.checks ≤ 2 ∧ j.code ≤ 2

/-- Each weight exceeds the largest sum of the lower terms, so every edge lowers the sum. -/
def potential (tests : Nat) (j : Job) : Nat :=
  576 * (tests + 1) * j.detector.toNat + 288 * (tests + 1) * j.confirm.toNat +
    144 * (tests + 1) * j.testing.toNat + 144 * j.remaining + 72 * j.control.toNat + 36 * j.read.toNat +
    12 * j.checks + 6 * j.isolation.toNat + 2 * j.code + j.retry.toNat

private theorem freshBounded (explicit detector : Bool) (tests : Nat) :
    Bounded tests (fresh explicit tests detector) := by
  simp [Bounded, fresh]

private theorem freshPotential (explicit detector : Bool) (tests : Nat) :
    potential tests (fresh explicit tests detector) < 1152 * (tests + 1) := by
  cases explicit <;> cases detector <;> dsimp only [potential, fresh, Bool.toNat, cond] <;> omega

/-- Every edge of the runner lowers the potential of its job and keeps the job within its bounds. -/
theorem stepDecreases (explicit : Bool) (tests : Nat) (j after : Job) (e : Edge) (bounded : Bounded tests j)
    (h : step everyRule explicit tests j e = some after) :
    potential tests after < potential tests j ∧ Bounded tests after := by
  obtain ⟨d, c, t, r, ctl, rd, chk, iso, cd, rt⟩ := j
  obtain ⟨hr, hs, hc⟩ := bounded
  dsimp only at hr hs hc
  cases e
  · cases t <;> cases iso <;> simp [step, everyRule] at h
    subst h
    constructor
    · dsimp only [potential, Bool.toNat, cond]; omega
    · exact ⟨hr, hs, hc⟩
  · cases t <;> cases ctl <;> simp [step, everyRule] at h
    subst h
    constructor
    · dsimp only [potential, Bool.toNat, cond]; omega
    · exact ⟨hr, hs, hc⟩
  · cases t <;> cases rd <;> simp [step, everyRule] at h
    subst h
    constructor
    · dsimp only [potential, Bool.toNat, cond]; omega
    · exact ⟨hr, hs, hc⟩
  · cases t <;> rcases chk with _ | chk <;> simp [step, everyRule] at h
    subst h
    constructor
    · dsimp only [potential, Bool.toNat, cond]; omega
    · exact ⟨hr, by dsimp only; omega, hc⟩
  · cases t <;> rcases r with _ | r <;> simp [step, everyRule] at h
    subst h
    constructor
    · dsimp only [potential, Bool.toNat, cond]; omega
    · exact ⟨by dsimp only; omega, hs, hc⟩
  · cases t <;> cases c <;> simp [step, everyRule] at h
    subst h
    constructor
    · dsimp only [potential, Bool.toNat, cond]; omega
    · exact ⟨Nat.le_refl tests, hs, hc⟩
  · cases d <;> simp [step, everyRule] at h
    subst h
    exact ⟨by cases explicit <;> dsimp only [potential, fresh, Bool.toNat, cond] <;> omega, freshBounded _ _ _⟩
  · rcases cd with _ | cd <;> simp [step, everyRule] at h
    subst h
    constructor
    · dsimp only [potential, Bool.toNat, cond]; omega
    · exact ⟨hr, hs, by dsimp only; omega⟩
  · cases rt <;> simp [step, everyRule] at h
    subst h
    constructor
    · dsimp only [potential, Bool.toNat, cond]; omega
    · exact ⟨hr, hs, hc⟩

theorem runsBounded (explicit : Bool) (tests : Nat) {job : Job} {es : List Edge}
    (runs : Runs everyRule explicit tests job es) : Bounded tests job → es.length ≤ potential tests job := by
  induction runs with
  | done => intro _; exact Nat.zero_le _
  | take job after e es h _ later =>
    intro bounded
    obtain ⟨lower, bounded'⟩ := stepDecreases explicit tests job after e bounded h
    have := later bounded'
    simp only [List.length_cons]
    omega

/-- The rules that the production source of the runner gives each edge. -/
def production : Rules where
  isolate := JobProgressRules.isolatedRepeatRunsOnce
  control := JobProgressRules.controlRepeatRunsOnce
  readCheck := JobProgressRules.readCheckRunsOnce
  syntaxCheck := JobProgressRules.syntaxChecksRunOnce
  next := JobProgressRules.recordAdvancesTheIndex
  confirm := JobProgressRules.confirmationRunsOnce
  discard := JobProgressRules.discardDropsTheDetector
  code := JobProgressRules.codeComparisonRunsOnce
  retry := JobProgressRules.compilerRetryRunsOnce

/-- The runner issues the tasks of a job through the known edges alone,
and each result returns to the job and the step of the call that issued its task.
After its first task, every finite run of a job issues fewer than `1152 * (tests + 1)` tasks. -/
theorem tasksOfEveryJobAreBounded (explicit detector : Bool) (tests : Nat) (es : List Edge)
    (runs : Runs production explicit tests (fresh explicit tests detector) es) :
    JobProgressRules.jobEdgesAreKnown = true ∧ JobProgressRules.resultFollowsItsTask = true ∧
      es.length < 1152 * (tests + 1) := by
  have rules : production = everyRule := by decide
  rw [rules] at runs
  have bound := runsBounded explicit tests runs (freshBounded explicit detector tests)
  have start := freshPotential explicit detector tests
  exact ⟨by decide, by decide, by omega⟩

/-- The first task of a job without tests is a compilation, and its result may ask for the retry before any other edge.
The model takes that edge from the start of every job, so the bound covers a job that starts either way. -/
theorem firstResultMayAskForTheRetry (explicit detector : Bool) (tests : Nat) :
    (step production explicit tests (fresh explicit tests detector) .retry).isSome := by
  simp [step, fresh]

/-- No endless sequence of edges is a run of a job: one of its prefixes is no run.
A job that answered every result with another task would take such a sequence. -/
theorem noJobIssuesTasksForever (explicit detector : Bool) (tests : Nat) (edges : Nat → Edge) :
    ∃ n, ¬ Runs production explicit tests (fresh explicit tests detector) ((List.range n).map edges) := by
  refine ⟨1152 * (tests + 1), fun runs => ?_⟩
  have bound := (tasksOfEveryJobAreBounded explicit detector tests _ runs).2.2
  simp at bound

/-- A job that an edge leaves unchanged can take that edge any number of times. -/
theorem fixedPointRunsForever (r : Rules) (explicit : Bool) (tests : Nat) (job : Job) (e : Edge)
    (h : step r explicit tests job e = some job) : ∀ k, Runs r explicit tests job (List.replicate k e)
  | 0 => .done job
  | k + 1 => .take job job e _ h (fixedPointRunsForever r explicit tests job e h k)

/-- Without any one of the rules, its edge leaves some job unchanged, so that job can take the edge without end. -/
theorem everyRuleIsNeeded :
    step { everyRule with isolate := false } false 1 (fresh false 1 false) .isolate = some (fresh false 1 false) ∧
      step { everyRule with control := false } false 1 (fresh false 1 false) .control =
        some (fresh false 1 false) ∧
      step { everyRule with readCheck := false } false 1 (fresh false 1 false) .readCheck =
        some (fresh false 1 false) ∧
      step { everyRule with syntaxCheck := false } false 1 (fresh false 1 false) .syntaxCheck =
        some (fresh false 1 false) ∧
      step { everyRule with next := false } false 1 (fresh false 1 false) .next = some (fresh false 1 false) ∧
      step { everyRule with confirm := false } true 1 (fresh true 1 false) .confirm = some (fresh true 1 false) ∧
      step { everyRule with discard := false } false 1 (fresh false 1 true) .discard = some (fresh false 1 true) ∧
      step { everyRule with code := false } false 1 { fresh false 1 false with testing := false } .code =
        some { fresh false 1 false with testing := false } ∧
      step { everyRule with retry := false } false 1 (fresh false 1 false) .retry = some (fresh false 1 false) := by
  decide

/-- A task in the ready queue of `_execute_jobs`: the test that it runs, if any,
and whether it repeats an overlapped failure alone. -/
structure Task where
  test : Option Nat
  isolated : Bool
  deriving DecidableEq, Repr

/-- `_take_ready` with no active test.
A test task waits while its test has a pending isolated repeat, unless `bypass` holds and the task is that repeat.
With no active test, the rules of locked and overlapping tests skip nothing. -/
def allowed (bypass : Bool) (retrying : Nat → Nat) (t : Task) : Bool :=
  match t.test with
  | none => true
  | some test => !(decide (0 < retrying test) && !(bypass && t.isolated))

def takeReady (bypass : Bool) (retrying : Nat → Nat) (ready : List Task) : Option Task :=
  ready.find? (allowed bypass retrying)

/-- `retrying` counts the pending isolated repeats of each test, and a test that ends leaves the active tests.
The scheduler gives the pool each task that `_take_ready` starts and keeps each job until its entry is published.
When no test runs and the ready queue holds every pending isolated repeat, `_take_ready` starts one of its tasks. -/
theorem idleQueueStartsATask (retrying : Nat → Nat) (ready : List Task)
    (accounted : ∀ test, 0 < retrying test → ∃ t ∈ ready, t.test = some test ∧ t.isolated = true)
    (nonempty : ready ≠ []) :
    JobProgressRules.retryingCountsIsolatedRepeats = true ∧
      JobProgressRules.finishedTestLeavesTheActiveSet = true ∧
      JobProgressRules.everyTaskReachesThePool = true ∧
      (takeReady JobProgressRules.isolatedRepeatSkipsTheWait retrying ready).isSome := by
  have bypass : JobProgressRules.isolatedRepeatSkipsTheWait = true := by decide
  refine ⟨by decide, by decide, by decide, ?_⟩
  rw [bypass, takeReady, List.find?_isSome]
  obtain ⟨first, rest, rfl⟩ := List.exists_cons_of_ne_nil nonempty
  cases found : first.test with
  | none => exact ⟨first, by simp, by simp [allowed, found]⟩
  | some test =>
    by_cases idle : retrying test = 0
    · exact ⟨first, by simp, by simp [allowed, found, idle]⟩
    · obtain ⟨alone, member, same, isolated⟩ := accounted test (Nat.pos_of_ne_zero idle)
      exact ⟨alone, member, by simp [allowed, same, isolated]⟩

/-- `_spread_jobs` on the jobs that have not started, in the order of the inventory.
It takes the first job whose first test can start beside the active tests, or the first of all when no such job is left. -/
def takeJob {α : Type} (idle : α → Bool) (jobs : List α) : Option (α × List α) :=
  match jobs.find? idle with
  | some job => some (job, jobs.eraseP idle)
  | none => jobs.head?.map fun job => (job, jobs.tail)

private theorem takenJobLeavesTheOthers {α : Type} (idle : α → Bool) (job : α) (jobs : List α)
    (found : jobs.find? idle = some job) : (job :: jobs.eraseP idle).Perm jobs := by
  induction jobs with
  | nil => simp at found
  | cons first later ih =>
    by_cases now : idle first = true
    · simp only [List.find?_cons, now, Option.some.injEq] at found
      subst found
      simp [now]
    · simp only [List.find?_cons, now] at found
      simp only [List.eraseP_cons, now]
      exact (List.Perm.swap first job _).trans ((ih found).cons first)

/-- Each call takes one job and keeps the others, and a call finds no job only when none is left.
An interruption leaves the jobs that no call took pending, so each job of the inventory starts once or stays pending. -/
theorem everyJobIsTakenOnce {α : Type} (idle : α → Bool) (jobs : List α) :
    JobProgressRules.spreadJobsKeepTheInventory = true ∧
      (∀ job rest, takeJob idle jobs = some (job, rest) → (job :: rest).Perm jobs) ∧
      (takeJob idle jobs = none ↔ jobs = []) := by
  refine ⟨by decide, ?_, ?_⟩
  · intro job rest taken
    unfold takeJob at taken
    split at taken
    · next chosen found =>
      simp only [Option.some.injEq, Prod.mk.injEq] at taken
      obtain ⟨rfl, rfl⟩ := taken
      exact takenJobLeavesTheOthers idle chosen jobs found
    · cases jobs with
      | nil => simp at taken
      | cons first later =>
        simp only [List.head?_cons, Option.map_some, List.tail_cons, Option.some.injEq, Prod.mk.injEq] at taken
        obtain ⟨rfl, rfl⟩ := taken
        exact List.Perm.refl _
  · unfold takeJob
    cases jobs with
    | nil => simp
    | cons first later => split <;> simp

/-- What the pool does when it can start nothing more. -/
inductive Idle where
  | wait
  | stop
  | retry
  deriving DecidableEq, Repr

/-- `_idle_action` of the pool, with the active tasks, the pending checkpoints, and the checkpoints that wait. -/
def idleAction (active pending waiting : Nat) : Idle :=
  if 0 < active then .wait else if pending = 0 then .stop else if 0 < waiting then .wait else .retry

/-- The pool stops only when no task runs and no checkpoint is pending.
With no running task, a pending checkpoint that the pool calls with a true argument publishes or raises. -/
theorem poolStopsOnlyWhenIdle (active pending waiting : Nat) (h : idleAction active pending waiting = .stop) :
    active = 0 ∧ pending = 0 ∧ JobProgressRules.poolStopsWhenIdle = true ∧
      JobProgressRules.checkpointPublishesWhenItMayWait = true := by
  unfold idleAction at h
  split at h
  · cases h
  · split at h
    · exact ⟨by omega, by assumption, by decide, by decide⟩
    · split at h <;> cases h

/-- `_flush` of the pool on its pending checkpoints, each a function from `may_wait` to whether it published.
The pool calls the first checkpoint until one declines, and it removes a checkpoint only after that one published.
While a task runs, `_flush` may return before any call, which keeps every checkpoint as a first one that declines does. -/
def flush (mayWait : Bool) : List (Bool → Bool) → List (Bool → Bool)
  | [] => []
  | c :: rest => if c mayWait then flush mayWait rest else c :: rest

/-- The checkpoints that the flush of a turn leaves pending when the turn begins with `running` tasks.
`bound` says that `_flush` lets a checkpoint wait exactly when no task stands in a slot. -/
def flushOfTurn (bound : Bool) (running : Nat) (cs : List (Bool → Bool)) : List (Bool → Bool) :=
  flush (bound && running == 0) cs

private theorem waitingFlushLeavesNothing (cs : List (Bool → Bool)) (publishes : ∀ c ∈ cs, c true = true) :
    flush true cs = [] := by
  induction cs with
  | nil => rfl
  | cons c rest ih =>
    have first := publishes c (List.mem_cons_self ..)
    have others := ih (fun later member => publishes later (List.mem_cons_of_mem _ member))
    simp [flush, first, others]

/-- A checkpoint that declines stays pending with every checkpoint after it. -/
theorem decliningCheckpointStaysPending (mayWait : Bool) (c : Bool → Bool) (rest : List (Bool → Bool))
    (declines : c mayWait = false) :
    JobProgressRules.flushWaitsWhenNoTaskRuns = true ∧ flush mayWait (c :: rest) = c :: rest := by
  exact ⟨by decide, by simp [flush, declines]⟩

/-- A turn of the pool flushes its checkpoints, starts tasks, and then asks `_idle_action`.
A task leaves its slot only after that question, so `active` there is at least `running` at the flush.
`publishes` says that each checkpoint called with a true argument publishes, and one that raises ends the run.
The pool waits only while a task runs, because a turn without one published every checkpoint that its flush met. -/
theorem idlePoolWaitsOnlyForATask (cs : List (Bool → Bool)) (publishes : ∀ c ∈ cs, c true = true)
    (running active pending : Nat) (started : running ≤ active)
    (waits :
      idleAction active pending (flushOfTurn JobProgressRules.flushWaitsWhenNoTaskRuns running cs).length = .wait) :
    JobProgressRules.checkpointPublishesWhenItMayWait = true ∧ 0 < active := by
  have bound : JobProgressRules.flushWaitsWhenNoTaskRuns = true := by decide
  refine ⟨by decide, ?_⟩
  rcases Nat.eq_zero_or_pos active with idle | busy
  · have none : running = 0 := by omega
    rw [bound, none, idle] at waits
    simp [flushOfTurn, waitingFlushLeavesNothing cs publishes, idleAction] at waits
    split at waits <;> cases waits
  · exact busy

theorem isolatedRepeatRunsOnceIsSourceBound : JobProgressRules.isolatedRepeatRunsOnce = true := by decide
theorem controlRepeatRunsOnceIsSourceBound : JobProgressRules.controlRepeatRunsOnce = true := by decide
theorem readCheckRunsOnceIsSourceBound : JobProgressRules.readCheckRunsOnce = true := by decide
theorem syntaxChecksRunOnceIsSourceBound : JobProgressRules.syntaxChecksRunOnce = true := by decide
theorem recordAdvancesTheIndexIsSourceBound : JobProgressRules.recordAdvancesTheIndex = true := by decide
theorem confirmationRunsOnceIsSourceBound : JobProgressRules.confirmationRunsOnce = true := by decide
theorem discardDropsTheDetectorIsSourceBound : JobProgressRules.discardDropsTheDetector = true := by decide
theorem codeComparisonRunsOnceIsSourceBound : JobProgressRules.codeComparisonRunsOnce = true := by decide
theorem compilerRetryRunsOnceIsSourceBound : JobProgressRules.compilerRetryRunsOnce = true := by decide
theorem isolatedRepeatSkipsTheWaitIsSourceBound : JobProgressRules.isolatedRepeatSkipsTheWait = true := by decide
theorem retryingCountsIsolatedRepeatsIsSourceBound : JobProgressRules.retryingCountsIsolatedRepeats = true := by
  decide
theorem finishedTestLeavesTheActiveSetIsSourceBound :
    JobProgressRules.finishedTestLeavesTheActiveSet = true := by
  decide
theorem everyTaskReachesThePoolIsSourceBound : JobProgressRules.everyTaskReachesThePool = true := by decide
theorem spreadJobsKeepTheInventoryIsSourceBound : JobProgressRules.spreadJobsKeepTheInventory = true := by decide
theorem poolStopsWhenIdleIsSourceBound : JobProgressRules.poolStopsWhenIdle = true := by decide
theorem flushWaitsWhenNoTaskRunsIsSourceBound : JobProgressRules.flushWaitsWhenNoTaskRuns = true := by decide
theorem checkpointPublishesWhenItMayWaitIsSourceBound :
    JobProgressRules.checkpointPublishesWhenItMayWait = true := by
  decide
theorem jobEdgesAreKnownIsSourceBound : JobProgressRules.jobEdgesAreKnown = true := by decide
theorem resultFollowsItsTaskIsSourceBound : JobProgressRules.resultFollowsItsTask = true := by decide

/-- Each subroutine that the rules rely on equals the text that was reviewed with them.
A rule reads some statements of a subroutine, and this rule keeps every other statement as the review found it. -/
theorem subroutinesKeepTheirReviewedTextIsSourceBound :
    JobProgressRules.subroutinesKeepTheirReviewedText = true := by
  decide

end JobProgress
