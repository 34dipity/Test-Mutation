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
The reason `no-record` stands for every reason that is no conflict of tests. -/

def results : List (String × Result) :=
  [("pass", .pass), ("fail", .fail), ("timeout", .timeout), ("overflow", .overflow)]

def flags : List (String × Bool) := [("0", false), ("1", true)]

def anomalies : List (String × Option Reason) :=
  [("-", none), ("conflicting-test", some .conflictingTest), ("no-record", some .noRecord)]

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

end VerdictTable
