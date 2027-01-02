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

example (run : Scheduler.Run) (alone : run.alone = true) (result : Scheduler.Result) :
    Scheduler.actionOf Scheduler.everyRule run result ≠ .again :=
  (isolatedRepeatAsksForNoOther run result alone).2

example (beside : Nat → Nat → Bool) (test : Option Nat) (alone : Bool) :
    (Scheduler.take Scheduler.everyRule beside (Scheduler.offer Scheduler.start test alone)).isSome :=
  (idleQueueStartsATask beside _ rfl (by simp [Scheduler.offer, Scheduler.start])).2

example (idle : Nat → Bool) (line inventory : List Scheduler.Job) (waiting : line ++ inventory ≠ []) :
    (Scheduler.turn Scheduler.everyRule idle line inventory).job ≠ none :=
  fun none => waiting ((everyJobIsTakenOnce idle line inventory).2.2 none)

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
#print axioms JobProgress.isolatedRepeatAsksForNoOther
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
#print axioms JobProgress.everyTaskReachesThePoolIsSourceBound
#print axioms JobProgress.inventoryKeepsEachJobIsSourceBound
#print axioms JobProgress.poolStopsWhenIdleIsSourceBound
#print axioms JobProgress.flushWaitsWhenNoTaskRunsIsSourceBound
#print axioms JobProgress.checkpointPublishesWhenItMayWaitIsSourceBound
#print axioms JobProgress.jobEdgesAreKnownIsSourceBound
#print axioms JobProgress.resultFollowsItsTaskIsSourceBound
#print axioms JobProgress.subroutinesKeepTheirReviewedTextIsSourceBound
