import JobProgress

open JobProgress

example (explicit detector : Bool) (tests : Nat) (es : List Edge)
    (runs : Runs production explicit tests (fresh explicit tests detector) es) : es.length < 1152 * (tests + 1) :=
  (tasksOfEveryJobAreBounded explicit detector tests es runs).2.2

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

example (active pending waiting : Nat) (h : idleAction active pending waiting = .stop) :
    active = 0 ∧ pending = 0 :=
  ⟨(poolStopsOnlyWhenIdle active pending waiting h).1, (poolStopsOnlyWhenIdle active pending waiting h).2.1⟩

#print axioms JobProgress.stepDecreases
#print axioms JobProgress.runsBounded
#print axioms JobProgress.tasksOfEveryJobAreBounded
#print axioms JobProgress.noJobIssuesTasksForever
#print axioms JobProgress.fixedPointRunsForever
#print axioms JobProgress.everyRuleIsNeeded
#print axioms JobProgress.idleQueueStartsATask
#print axioms JobProgress.poolStopsOnlyWhenIdle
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
#print axioms JobProgress.poolStopsWhenIdleIsSourceBound
#print axioms JobProgress.checkpointPublishesWhenItMayWaitIsSourceBound
#print axioms JobProgress.jobEdgesAreKnownIsSourceBound
#print axioms JobProgress.resultFollowsItsTaskIsSourceBound
#print axioms JobProgress.subroutinesKeepTheirReviewedTextIsSourceBound
