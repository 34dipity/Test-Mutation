import VerdictCore

/-!
# The table of the verdict model

`main` prints what the model does for every observation and every state of a finite abstraction.
`check.pl` compares the printed table with `t/unit/fixtures/verdict-model.txt`.
`t/unit/verdict-model.t` runs `Test::Mutation::Verdict` on every row of that file.
-/

namespace VerdictTable

open VerdictCore

/-! ## The observations of the abstraction

Each list names the values of one field in the spelling of the Perl code.
The reason `no-record` stands for every reason that is no conflict of tests, and `missingVerdicts` names each of them. -/

def results : List (String × Result) :=
  [("pass", .pass), ("fail", .fail), ("timeout", .timeout), ("overflow", .overflow)]

def flags : List (String × Bool) := [("0", false), ("1", true)]

def anomalies : List (String × Option Reason) :=
  [("-", none), ("conflicting-test", some .conflictingTest), ("no-record", some .noRecord)]

/-- The reasons of `NoVerdict` in the catalog, which an anomaly carries. -/
def missingVerdicts : List Reason :=
  [.loadedAroundHook, .outsideCopy, .noRecord, .shimError, .unstableTest, .conflictingTest, .projectChanged,
    .buildCopyNotUpdated, .slotNotRestored]

def invalidCalls : List (String × Option Nat) := [("-", none), ("named", some 0)]

def readChecks : List (String × Option ReadCheck) :=
  [("-", none), ("pass", some .pass), ("fail", some .fail), ("timeout", some .timeout),
    ("overflow", some .overflow), ("compile-error", some .compileError)]

def syntaxChecks : List (String × Option SyntaxCheck) :=
  [("-", none), ("ok", some .ok), ("parse", some .parse), ("compile-phase", some .compilePhase),
    ("standalone", some .standalone)]

/-- The fields in the order of the letters, where the last field changes fastest. -/
def columns : List (String × List String) :=
  [("result", results.map Prod.fst), ("served", flags.map Prod.fst), ("load_failed", flags.map Prod.fst),
    ("bypassed", flags.map Prod.fst), ("anomaly", anomalies.map Prod.fst),
    ("invalid_call", invalidCalls.map Prod.fst), ("read_check", readChecks.map Prod.fst),
    ("syntax", syntaxChecks.map Prod.fst)]

/-- The observations that share their first four fields, each with its spelling.
Test 0 is the test of the observation, and test 1 is an earlier test. -/
def observationsOf (head : String) (result : Result) (served loadFailed bypassed : Bool) :
    List (String × Observation) :=
  anomalies.flatMap fun (a, anomaly) => invalidCalls.flatMap fun (i, invalidCall) =>
  readChecks.flatMap fun (r, readCheck) => syntaxChecks.map fun (s, syntaxCheck) =>
    (s!"{head} anomaly={a} invalid_call={i} read_check={r} syntax={s}",
      { test := 0, result, served, loadFailed, bypassed, anomaly, invalidCall, readCheck, syntaxCheck })

def groups : List (String × List (String × Observation)) :=
  results.flatMap fun (r, result) => flags.flatMap fun (s, served) => flags.flatMap fun (l, loadFailed) =>
  flags.map fun (b, bypassed) =>
    let head := s!"result={r} served={s} load_failed={l} bypassed={b}"
    (head, observationsOf head result served loadFailed bypassed)

/-- The observations that the Perl code refuses, since no runner gives them:
a compile error without its kind, and a failed load without a syntax check. -/
def refused (o : Observation) : Bool :=
  o.anomaly.isNone && !o.bypassed && o.invalidCall.isNone &&
    match o.readCheck with
    | some .compileError => o.syntaxCheck == none || o.syntaxCheck == some .ok
    | some _ => false
    | none => (limit o.result).isNone && o.served && o.loadFailed && o.syntaxCheck.isNone

def accepted : List (String × Observation) := (groups.flatMap Prod.snd).filter fun (_, o) => !refused o

/-! ## The states of the abstraction -/

/-- No waiting value, and each waiting value that `step` leaves for an earlier test. -/
def waitings : List (Option Waiting) :=
  [none, some ⟨.noVerdict, 1, .conflictingTest⟩, some ⟨.noVerdict, 1, .unstableTest⟩,
    some ⟨.timeout, 1, .timeLimit⟩, some ⟨.timeout, 1, .outputLimit⟩]

/-- The undecided states with a count of tests, where the budget leaves room for at most one timeout. -/
def undecided (tests : Nat) : List State :=
  flags.flatMap fun (_, served) => waitings.flatMap fun waiting => [0, 1].map fun timeouts =>
    { status := none, served, tests, by_ := none, reason := none, waiting, timeouts }

/-- One state for each status that `step` decides. -/
def decided : List State :=
  let decisions : List (Status × Option Reason) :=
    [(.killed, none), (.compileError, some .parse), (.noVerdict, some .unstableTest), (.timeout, some .timeLimit)]
  decisions.map fun (status, reason) =>
    { status := some status, served := true, tests := 2, by_ := some 1, reason, waiting := none, timeouts := 1 }

/-- The states of the rows of `step`. -/
def stepped : List State := undecided 1 ++ decided

/-- The states of the rows of `conclude`, where no test ran or one test ran. -/
def states : List State := stepped ++ undecided 0

/-! ## The inventories of the abstraction -/

def statuses : List Status :=
  [.killed, .survived, .noCoverage, .timeout, .compileError, .noVerdict, .ignored, .pending]

def paths : List (String × Nat) := [("A", 0), ("B", 1)]

def digests : List (String × Option Nat) := [("-", none), ("x", some 0), ("y", some 1)]

/-- One status for each role of the score. -/
def scored : List Status := [.killed, .survived, .timeout]

/-! ## The spelling of a state -/

def spellStatus : Status → String
  | .killed => "Killed"
  | .survived => "Survived"
  | .noCoverage => "NoCoverage"
  | .timeout => "Timeout"
  | .compileError => "CompileError"
  | .noVerdict => "NoVerdict"
  | .ignored => "Ignored"
  | .pending => "Pending"

def spellRole : Role → String
  | .detected => "detected"
  | .undetected => "undetected"
  | .outside => "outside"

def spellReason : Reason → String
  | .unreached => "unreached"
  | .notLoaded => "not-loaded"
  | .timeLimit => "time-limit"
  | .outputLimit => "output-limit"
  | .parse => "parse"
  | .compilePhase => "compile-phase"
  | .standalone => "standalone"
  | .loadedAroundHook => "loaded-around-hook"
  | .outsideCopy => "outside-copy"
  | .noRecord => "no-record"
  | .shimError => "shim-error"
  | .unstableTest => "unstable-test"
  | .conflictingTest => "conflicting-test"
  | .projectChanged => "project-changed"
  | .buildCopyNotUpdated => "build-copy-not-updated"
  | .slotNotRestored => "slot-not-restored"
  | .suppressed => "suppressed"
  | .sameCodeAsOriginal => "same-code-as-original"
  | .sameCodeAsMutant => "same-code-as-mutant"
  | .interrupted => "interrupted"

def spellTest (test : TestId) : String := if test = 0 then "current" else "earlier"

def optional (spell : α → String) (value : Option α) : String := (value.map spell).getD "-"

def spellWaiting (w : Waiting) : String :=
  s!"{spellStatus w.status}:{spellReason w.reason}:{spellTest w.by_}"

def fieldsOf (s : State) : List (String × String) :=
  [("status", optional spellStatus s.status), ("served", if s.served then "1" else "0"),
    ("tests", toString s.tests), ("by", optional spellTest s.by_), ("reason", optional spellReason s.reason),
    ("waiting", optional spellWaiting s.waiting), ("timeouts", toString s.timeouts)]

def spellFields (fields : List (String × String)) : String :=
  if fields.isEmpty then "-" else String.intercalate " " (fields.map fun (name, value) => s!"{name}={value}")

/-- The fields that the later state spells in another way. -/
def changes (before after : State) : String :=
  spellFields (((fieldsOf before).zip (fieldsOf after)).filterMap fun (b, a) =>
    if b.2 == a.2 then none else some a)

/-! ## The rows -/

/-- The effects of the accepted observations, each with the observation that first has it. -/
def effects : List (Effect × String × Observation) :=
  accepted.foldl (init := []) fun seen (spelling, o) =>
    let effect := classify sourceRules o
    if seen.any (·.1 == effect) then seen else seen ++ [(effect, spelling, o)]

def letter (index : Nat) : Char := Char.ofNat ('a'.toNat + index)

def letterOf (o : Observation) : Char :=
  if refused o then '!' else ((effects.findIdx? (·.1 == classify sourceRules o)).map letter).getD '?'

def entries : List (String × Entry) :=
  paths.flatMap fun (p, path) => digests.flatMap fun (d, digest) => scored.map fun status =>
    (s!"{p}:{d}:{spellStatus status}", { path, digest, status })

/-- Which of the later two entries `conclude_inventory` ignores. -/
def ignoredOf (undetectedOnly : Bool) (first second third : Entry) : Char :=
  match dedup undetectedOnly (fun _ => false) [first, second, third] with
  | [_, .ignored, .ignored] => 'b'
  | [_, .ignored, _] => '2'
  | [_, _, .ignored] => '3'
  | _ => '.'

def inventoryOf (undetectedOnly : Bool) (first : Entry) : List Char :=
  entries.flatMap fun (_, second) => entries.map fun (_, third) => ignoredOf undetectedOnly first second third

/-! ## The alternatives

A row that an alternative changes makes the unit test fail for a code that follows the alternative. -/

def alternatives : List (String × Rules) :=
  [("decidedGuard", { sourceRules with decidedGuard := false }),
    ("conflictWaits", { sourceRules with conflictWaits := false }),
    ("limitBeforeLoad", { sourceRules with limitBeforeLoad := false }),
    ("servedAfterLoad", { sourceRules with servedAfterLoad := false }),
    ("loadFailureFirst", { sourceRules with loadFailureFirst := false }),
    ("timeoutKeepsWaiting", { sourceRules with timeoutKeepsWaiting := false }),
    ("timeoutStep", { sourceRules with timeoutStep := 0 }),
    ("timeoutsTried", { sourceRules with timeoutsTried := 1 }),
    ("waitsBelowBudget", { sourceRules with waitsBelowBudget := false }),
    ("survivedNeedsLoad", { sourceRules with survivedNeedsLoad := false })]

/-- One observation for each pair of effects that the source rules and the alternative give,
since `step` reads only the test and the effect of an observation. -/
def distinguished (r : Rules) : List Observation :=
  (accepted.foldl (init := []) fun seen (_, o) =>
    let pair := (classify sourceRules o, classify r o)
    if seen.any (·.1 == pair) then seen else seen ++ [(pair, o)]).map Prod.snd

def rowsChangedBy (r : Rules) : Nat :=
  let observations := distinguished r
  (stepped.map fun s => observations.countP fun o =>
      changes s (step r s o) != changes s (step sourceRules s o)).sum +
    states.countP fun s => changes s (conclude r s) != changes s (conclude sourceRules s)

def inventoriesChanged : Nat :=
  (entries.map fun (_, first) =>
    ((inventoryOf dedupUndetectedOnly first).zip (inventoryOf (!dedupUndetectedOnly) first)).countP
      fun (a, b) => a != b).sum

end VerdictTable

open VerdictTable VerdictCore

def main : IO UInt32 := do
  for (name, values) in columns do
    IO.println s!"column\t{name}\t{String.intercalate "," values}"
  for (head, observations) in groups do
    IO.println s!"effects\t{head}\t{String.ofList (observations.map fun (_, o) => letterOf o)}"
  for ((_, spelling, _), index) in effects.zipIdx do
    IO.println s!"effect\t{letter index}\t{spelling}"
  for (s, number) in states.zipIdx do
    IO.println s!"state\t{number}\t{spellFields (fieldsOf s)}"
  IO.println s!"start\t{spellFields (fieldsOf start)}"
  for reason in missingVerdicts do
    let observation := { quiet 0 with anomaly := some reason }
    IO.println s!"anomaly\t{spellReason reason}\t{changes start (step sourceRules start observation)}"
  for (s, number) in stepped.zipIdx do
    for ((_, _, o), index) in effects.zipIdx do
      IO.println s!"step\t{number}\t{letter index}\t{changes s (step sourceRules s o)}"
    IO.println s!"step\t{number}\t!\t{if s.status.isSome then "-" else "refused"}"
  for (s, number) in states.zipIdx do
    IO.println s!"conclude\t{number}\t{changes s (conclude sourceRules s)}"
  for status in statuses do
    IO.println s!"role\t{spellStatus status}\t{spellRole status.role}"
  IO.println s!"entry\tpath\t{String.intercalate "," (paths.map Prod.fst)}"
  IO.println s!"entry\tdigest\t{String.intercalate "," (digests.map Prod.fst)}"
  IO.println s!"entry\tstatus\t{String.intercalate "," (scored.map spellStatus)}"
  for (spelling, first) in entries do
    IO.println s!"inventory\t{spelling}\t{String.ofList (inventoryOf dedupUndetectedOnly first)}"
  let counts := (alternatives.map fun (name, rules) => (name, rowsChangedBy rules)) ++
    [("dedupUndetectedOnly", inventoriesChanged)]
  for (name, rows) in counts do
    IO.println s!"alternative\t{name}\t{rows}"
  return if counts.any (·.2 == 0) then 1 else 0
