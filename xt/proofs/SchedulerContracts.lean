import Scheduler

open Scheduler

example (beside : Nat → Nat → Bool) (test : Nat) (alone : Bool) :
    (take everyRule beside (offer start (some test) alone)).isSome :=
  idleSchedulerStartsATask beside _ rfl (by simp [offer, start])

example (beside : Nat → Nat → Bool) (s : State) (reached : Path beside start s) (a b : Run) (ha : a ∈ s.running)
    (hb : b ∈ s.running) (different : a.number ≠ b.number) (same : a.test = b.test) : a.overlapped = true :=
  ((pathKeepsSound startIsSound reached).marked a ha b hb different same).1

example (idle : Nat → Bool) (jobs : List Job) (none : (turn everyRule idle [] jobs).job = none) : jobs = [] := by
  simpa using turnEndsWithTheLastJob everyRule idle [] jobs none

#print axioms Scheduler.idleSchedulerStartsATask
#print axioms Scheduler.everyTicketStartsOnce
#print axioms Scheduler.stepKeepsSound
#print axioms Scheduler.pathKeepsSound
#print axioms Scheduler.startIsSound
#print axioms Scheduler.recordedFailureRanAlone
#print axioms Scheduler.conflictingTestRunsSingly
#print axioms Scheduler.repeatEndsItsJobStep
#print axioms Scheduler.turnKeepsEachJob
#print axioms Scheduler.turnEndsWithTheLastJob
#print axioms Scheduler.overlapIsTheLastResort
