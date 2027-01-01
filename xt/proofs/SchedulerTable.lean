import Scheduler

/-!
# The table of the scheduler

`main` prints what the model does in every state of a finite abstraction with at most two runs of two tests.
`check.pl` compares the printed table with `t/unit/fixtures/scheduler-model.txt`.
`t/unit/scheduler-model.t` runs `Test::Mutation::Scheduler` on every row of that file.
-/

namespace SchedulerTable

open Scheduler

def nameOf (test : Nat) : String := ["A", "B", "C"].getD test "?"

/-! ## The letters

Each letter stands for one ticket, for one run, or for one job, and a word stands for a list of them. -/

def tickets : List (Char × Option Nat × Bool) :=
  [('c', none, false), ('a', some 0, false), ('r', some 0, true), ('b', some 1, false)]

def runs : List (Char × Nat × Bool × Bool) :=
  [('a', 0, false, false), ('o', 0, false, true), ('r', 0, true, false), ('b', 1, false, false),
    ('p', 1, false, true), ('q', 1, true, false)]

def jobs : List (Char × Option Nat) := [('n', none), ('a', some 0), ('b', some 1), ('c', some 2)]

/-- The words with at most `length` letters, each shorter word before the longer ones. -/
def words (letters : List α) : Nat → List (List α)
  | 0 => [[]]
  | length + 1 =>
    let shorter := words letters length
    shorter ++ (shorter.filter (·.length == length)).flatMap fun word => letters.map fun letter => word ++ [letter]

def queues : List (List (Char × Option Nat × Bool)) := words tickets 3

def groups : List (List (Char × Nat × Bool × Bool)) := words runs 2

/-- A line holds only jobs with a test, because a job without one starts at once. -/
def lines : List (List (Char × Option Nat)) := words (jobs.filter (·.2.isSome)) 2

def inventories : List (List (Char × Option Nat)) := words jobs 2

def spell (word : List Char) : String := if word.isEmpty then "-" else String.ofList word

def digit (n : Nat) : Char := Char.ofNat ('0'.toNat + n)

/-- The state with the runs and the tickets of two words.
The runs have the numbers from 0, and the tickets follow them. -/
def stateOf (group : List (Char × Nat × Bool × Bool)) (queue : List (Char × Option Nat × Bool)) (apart : List Nat) :
    State :=
  { issued := group.length + queue.length,
    running := group.zipIdx.map fun ((_, test, alone, overlapped), number) => ⟨number, test, alone, overlapped⟩,
    ready := queue.zipIdx.map fun ((_, test, alone), place) => ⟨group.length + place, test, alone⟩,
    apart }

def keptApart : List (String × List Nat) := [("-", []), ("A", [0])]

/-- Each schedule of a project by the pair of tests that it keeps from overlapping: the one that starts and one that runs. -/
def schedules : List (String × (Nat → Nat → Bool)) :=
  [("-", fun _ _ => true), ("AA", fun t u => !(t == 0 && u == 0)), ("AB", fun t u => !(t == 0 && u == 1)),
    ("BA", fun t u => !(t == 1 && u == 0))]

/-! ## The rows -/

/-- The place of the ticket that starts for each queue, or a dash. -/
def taken (r : Rules) (group : List (Char × Nat × Bool × Bool)) (apart : List Nat) (beside : Nat → Nat → Bool) :
    List Char :=
  queues.map fun queue =>
    match take r beside (stateOf group queue apart) with
    | none => '-'
    | some (ticket, _) => digit (1 + ticket.number - group.length)

def letterOfRun (run : Run) : Char :=
  ((runs.find? fun (_, test, alone, overlapped) =>
    test == run.test && alone == run.alone && overlapped == run.overlapped).map Prod.fst).getD '?'

/-- The running tests after the start of a ticket. -/
def after (r : Rules) (group : List (Char × Nat × Bool × Bool)) (ticket : Char × Option Nat × Bool) : List Char :=
  let s := stateOf group [ticket] []
  match ticket.2.1 with
  | none => s.running.map letterOfRun
  | some test => (begun r s ⟨group.length, some test, ticket.2.2⟩ test).map letterOfRun

/-- Each ticket beside each group of runs that lets it start under a schedule without an order. -/
def starts : List (List (Char × Nat × Bool × Bool) × Char × Option Nat × Bool) :=
  groups.flatMap fun group => (tickets.filter fun ticket =>
    (take everyRule (fun _ _ => true) (stateOf group [ticket] [])).isSome).map fun ticket => (group, ticket)

def results : List (String × Result) :=
  [("pass", .pass), ("fail", .fail), ("timeout", .timeout), ("overflow", .overflow)]

end SchedulerTable
