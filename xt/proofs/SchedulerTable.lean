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

def spellAction : Action → String
  | .record => "record"
  | .again => "again"
  | .conflict => "conflict"

/-- The action at the end of a run, and the tests that the scheduler keeps apart after it. -/
def ending (r : Rules) (run : Char × Nat × Bool × Bool) (result : Result) : String × String :=
  let (action, s) := ended r (stateOf [run] [] []) 0 result
  (spellAction action, spell (s.apart.flatMap fun test => (nameOf test).toList))

/-- The place of the job that starts and the number of the jobs that leave the inventory for it.
Both numbers give the whole turn, because the other drawn jobs join the line in their order. -/
def turned (r : Rules) (group : List (Char × Nat × Bool × Bool)) (beside : Nat → Nat → Bool)
    (line inventory : List (Char × Option Nat)) : List Char :=
  let number (word : List (Char × Option Nat)) (first : Nat) : List Job :=
    word.zipIdx.map fun ((_, test), at_) => ⟨first + at_, test⟩
  let waiting := number line 1
  let rest := number inventory (1 + line.length)
  let next := turn r (idle beside (stateOf group [] [])) waiting rest
  let drawn := inventory.length - next.inventory.length
  let left := (waiting ++ rest.take drawn).filter fun job => some job != next.job
  if r.servesInOrder && (next.line != left || next.inventory != rest.drop drawn) then ['?', '?']
  else [(next.job.map fun job => digit job.place).getD '-', digit drawn]

/-- The turns of every inventory beside every line. -/
def turns (r : Rules) (group : List (Char × Nat × Bool × Bool)) (beside : Nat → Nat → Bool) : List (List Char) :=
  lines.flatMap fun line => inventories.map (turned r group beside line)

/-- The groups of the rows of a turn: no run, one run of each test, and one of both. -/
def occupied : List (List (Char × Nat × Bool × Bool)) :=
  groups.filter fun group => group.map Prod.fst ∈ [[], ['a'], ['b'], ['a', 'b']]

/-! ## The alternatives -/

def alternatives : List (String × Rules) :=
  [("yieldsToRepeat", { everyRule with yieldsToRepeat := false }),
    ("repeatRunsAlone", { everyRule with repeatRunsAlone := false }),
    ("keepsApart", { everyRule with keepsApart := false }),
    ("followsProject", { everyRule with followsProject := false }),
    ("marksOthers", { everyRule with marksOthers := false }),
    ("marksItself", { everyRule with marksItself := false }),
    ("repeatsOverlappedOnly", { everyRule with repeatsOverlappedOnly := false }),
    ("repeatsTimeout", { everyRule with repeatsTimeout := false }),
    ("recordsOverflow", { everyRule with recordsOverflow := false }),
    ("repeatsOnce", { everyRule with repeatsOnce := false }),
    ("findsConflict", { everyRule with findsConflict := false }),
    ("prefersIdle", { everyRule with prefersIdle := false }),
    ("servesInOrder", { everyRule with servesInOrder := false }),
    ("drawsBeforeItOverlaps", { everyRule with drawsBeforeItOverlaps := false })]

def differing [BEq α] (wrong right : List α) : Nat := (wrong.zip right).countP fun (w, t) => w != t

/-- The number of results in the table that an alternative changes. -/
def changedBy (r : Rules) : Nat :=
  (groups.flatMap fun group => keptApart.flatMap fun (_, apart) => schedules.map fun (_, beside) =>
      differing (taken r group apart beside) (taken everyRule group apart beside)).sum +
    (starts.countP fun (group, ticket) => after r group ticket != after everyRule group ticket) +
    (runs.flatMap fun run => results.map fun (_, result) =>
      if ending r run result == ending everyRule run result then 0 else 1).sum +
    (occupied.flatMap fun group => schedules.map fun (_, beside) =>
      differing (turns r group beside) (turns everyRule group beside)).sum

end SchedulerTable

open Scheduler SchedulerTable

def main : IO UInt32 := do
  let bit (value : Bool) := if value then "1" else "0"
  let name (test : Option Nat) := (test.map nameOf).getD "-"
  for (letter, test, alone) in tickets do
    IO.println s!"ticket\t{letter}\ttest={name test} alone={bit alone}"
  for (letter, test, alone, overlapped) in runs do
    IO.println s!"run\t{letter}\ttest={nameOf test} alone={bit alone} overlapped={bit overlapped}"
  for (letter, test) in jobs do
    IO.println s!"job\t{letter}\ttest={name test}"
  IO.println s!"queues\t{String.intercalate "," (queues.map fun queue => spell (queue.map Prod.fst))}"
  IO.println s!"lines\t{String.intercalate "," (lines.map fun line => spell (line.map Prod.fst))}"
  IO.println s!"inventories\t{String.intercalate "," (inventories.map fun rest => spell (rest.map Prod.fst))}"
  for group in groups do
    for (apart, tests) in keptApart do
      for (schedule, beside) in schedules do
        let places := String.ofList (taken everyRule group tests beside)
        IO.println s!"take\t{spell (group.map Prod.fst)}\t{apart}\t{schedule}\t{places}"
  for (group, ticket) in starts do
    IO.println s!"begun\t{spell (group.map Prod.fst)}\t{ticket.1}\t{spell (after everyRule group ticket)}"
  for run in runs do
    for (spelling, result) in results do
      let (action, apart) := ending everyRule run result
      IO.println s!"ended\t{run.1}\t{spelling}\t{action}\t{apart}"
  let mut whole := true
  for group in occupied do
    for (schedule, beside) in schedules do
      let codes := (turns everyRule group beside).flatten
      whole := whole && !codes.contains '?'
      IO.println s!"turn\t{spell (group.map Prod.fst)}\t{schedule}\t{String.ofList codes}"
  let counts := alternatives.map fun (name, rules) => (name, changedBy rules)
  for (name, rows) in counts do
    IO.println s!"alternative\t{name}\t{rows}"
  return if whole && counts.all (·.2 != 0) then 0 else 1
