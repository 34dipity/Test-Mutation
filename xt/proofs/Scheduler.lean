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

end Scheduler
