import JobProgress

open JobProgress

example (explicit detector : Bool) (tests : Nat) (es : List Edge)
    (runs : Runs production explicit tests (fresh explicit tests detector) es) : es.length < 1152 * (tests + 1) :=
  (tasksOfEveryJobAreBounded explicit detector tests es runs).2.2

example (explicit detector : Bool) (tests : Nat) :
    (step production explicit tests (fresh explicit tests detector) .retry).isSome :=
  firstResultMayAskForTheRetry explicit detector tests

example (explicit detector : Bool) (tests : Nat) (edges : Nat → Edge) :
    ∃ n, ¬ Runs production explicit tests (fresh explicit tests detector) ((List.range n).map edges) :=
  noJobIssuesTasksForever explicit detector tests edges

example (r : Rules) (explicit : Bool) (tests : Nat) (job : Job) (e : Edge)
    (h : step r explicit tests job e = some job) (k : Nat) : Runs r explicit tests job (List.replicate k e) :=
  fixedPointRunsForever r explicit tests job e h k

example (retrying : Nat → Nat) (ready : List Task)
    (accounted : ∀ test, 0 < retrying test → ∃ t ∈ ready, t.test = some test ∧ t.isolated = true)
    (nonempty : ready ≠ []) : (takeReady JobProgressRules.isolatedRepeatSkipsTheWait retrying ready).isSome :=
  (idleQueueStartsATask retrying ready accounted nonempty).2.2.2

example {α : Type} (idle : α → Bool) (jobs rest : List α) (job : α) (taken : takeJob idle jobs = some (job, rest)) :
    (job :: rest).Perm jobs :=
  (everyJobIsTakenOnce idle jobs).2.1 job rest taken

example {α : Type} (idle : α → Bool) (jobs : List α) (waiting : jobs ≠ []) : takeJob idle jobs ≠ none :=
  fun none => waiting ((everyJobIsTakenOnce idle jobs).2.2.1 none)

example (active pending waiting : Nat) (h : idleAction active pending waiting = .stop) :
    active = 0 ∧ pending = 0 :=
  ⟨(poolStopsOnlyWhenIdle active pending waiting h).1, (poolStopsOnlyWhenIdle active pending waiting h).2.1⟩

example (mayWait : Bool) (c : Bool → Bool) (rest : List (Bool → Bool)) (declines : c mayWait = false) :
    flush mayWait (c :: rest) = c :: rest :=
  (decliningCheckpointStaysPending mayWait c rest declines).2

example (cs : List (Bool → Bool)) (publishes : ∀ c ∈ cs, c true = true) (running active pending : Nat)
    (started : running ≤ active)
    (waits :
      idleAction active pending (flushOfTurn JobProgressRules.flushWaitsWhenNoTaskRuns running cs).length = .wait) :
    0 < active :=
  (idlePoolWaitsOnlyForATask cs publishes running active pending started waits).2

#print axioms JobProgress.stepDecreases
#print axioms JobProgress.runsBounded
#print axioms JobProgress.tasksOfEveryJobAreBounded
#print axioms JobProgress.firstResultMayAskForTheRetry
#print axioms JobProgress.noJobIssuesTasksForever
#print axioms JobProgress.fixedPointRunsForever
#print axioms JobProgress.everyRuleIsNeeded
#print axioms JobProgress.idleQueueStartsATask
#print axioms JobProgress.everyJobIsTakenOnce
#print axioms JobProgress.poolStopsOnlyWhenIdle
#print axioms JobProgress.decliningCheckpointStaysPending
#print axioms JobProgress.idlePoolWaitsOnlyForATask
#print axioms JobProgress.isolatedRepeatRunsOnceIsSourceBound
#print axioms JobProgress.controlRepeatRunsOnceIsSourceBound
#print axioms JobProgress.readCheckRunsOnceIsSourceBound
#print axioms JobProgress.syntaxChecksRunOnceIsSourceBound
#print axioms JobProgress.recordAdvancesTheIndexIsSourceBound
#print axioms JobProgress.confirmationRunsOnceIsSourceBound
#print axioms JobProgress.discardDropsTheDetectorIsSourceBound
#print axioms JobProgress.codeComparisonRunsOnceIsSourceBound
#print axioms JobProgress.compilerRetryRunsOnceIsSourceBound
#print axioms JobProgress.isolatedRepeatSkipsTheWaitIsSourceBound
#print axioms JobProgress.retryingCountsIsolatedRepeatsIsSourceBound
#print axioms JobProgress.finishedTestLeavesTheActiveSetIsSourceBound
#print axioms JobProgress.everyTaskReachesThePoolIsSourceBound
#print axioms JobProgress.spreadJobsKeepTheInventoryIsSourceBound
#print axioms JobProgress.poolStopsWhenIdleIsSourceBound
#print axioms JobProgress.flushWaitsWhenNoTaskRunsIsSourceBound
#print axioms JobProgress.checkpointPublishesWhenItMayWaitIsSourceBound
#print axioms JobProgress.jobEdgesAreKnownIsSourceBound
#print axioms JobProgress.resultFollowsItsTaskIsSourceBound
#print axioms JobProgress.subroutinesKeepTheirReviewedTextIsSourceBound
