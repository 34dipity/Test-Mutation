import Std
import Measurement
import CoverageRecordRules

namespace CoverageRecord

/-- A record that reaches a handler of `Record::parse`.
A `hit` names a line of a path that ran, and a `load` is a `seen` or `blind` record that serves its path. -/
inductive Event where
  | hit (path line : Nat)
  | load (path : Nat)
  deriving DecidableEq, Repr

/-- The hit lines of a task record, for each path. -/
abbrev Lines := Nat → Nat → Bool

def empty : Lines := fun _ _ => false

/-- The hits of `path` start again. -/
def restart (lines : Lines) (path : Nat) : Lines :=
  fun p l => if p = path then false else lines p l

/-- `_served` keeps the entry of a path seen before when `keeps` holds, and starts it again otherwise. -/
def served (keeps : Bool) (lines : Lines) (path : Nat) : Lines :=
  if keeps then lines else restart lines path

/-- Every handler serves the path of its record.
A hit adds its line when `adds` holds, and a load starts the hits of its path again unless `loadsKeep` holds. -/
def apply (adds keeps loadsKeep : Bool) (lines : Lines) : Event → Lines
  | .hit path line =>
    if adds then fun p l => served keeps lines path p l || decide (p = path ∧ l = line)
    else served keeps lines path
  | .load path => if loadsKeep then served keeps lines path else restart (served keeps lines path) path

/-- One interpreter stream applies its records in order. -/
def stream (adds keeps loadsKeep : Bool) (lines : Lines) (events : List Event) : Lines :=
  events.foldl (apply adds keeps loadsKeep) lines

/-- `parse` folds every stream into one record when `one` holds, and starts the record again for each stream otherwise. -/
def parse (one adds keeps loadsKeep : Bool) (streams : List (List Event)) : Lines :=
  streams.foldl (fun lines events => stream adds keeps loadsKeep (if one then lines else empty) events) empty

/-- The coverage witness of one stream: the lines that its hits name. -/
def witness (events : List Event) : Measurement.CoverageWitness (Nat × Nat) :=
  fun point => events.contains (.hit point.1 point.2)

/-- The record that the rules of the production source describe. -/
def production (streams : List (List Event)) : Lines :=
  parse CoverageRecordRules.oneRecordForAllStreams CoverageRecordRules.hitAddsItsLine
    CoverageRecordRules.servedKeepsHits CoverageRecordRules.onlyHitWritesHits streams

private theorem streamAdds (lines : Lines) (events : List Event) (path line : Nat) :
    stream true true true lines events path line = (lines path line || witness events (path, line)) := by
  induction events generalizing lines with
  | nil => simp [stream, witness]
  | cons event events ih =>
    simp only [stream, List.foldl_cons] at ih ⊢
    rw [ih]
    cases event <;> simp [apply, served, witness, Bool.or_assoc]

private theorem foldUnion (acc : Lines) (streams : List (List Event)) (path line : Nat) :
    streams.foldl (stream true true true) acc path line =
      (acc path line || Measurement.compactCoverage (streams.map witness) (path, line)) := by
  induction streams generalizing acc with
  | nil => simp [Measurement.compactCoverage]
  | cons events streams ih =>
    simp only [List.foldl_cons, List.map_cons, Measurement.compactCoverage, Measurement.coverageMerge]
    rw [ih]
    simp [streamAdds, Bool.or_assoc]

/-- The record of a task holds exactly the union of the hit lines of its streams. -/
theorem recordIsUnion (streams : List (List Event)) (path line : Nat) :
    production streams path line = Measurement.compactCoverage (streams.map witness) (path, line) := by
  have one : CoverageRecordRules.oneRecordForAllStreams = true := by decide
  have adds : CoverageRecordRules.hitAddsItsLine = true := by decide
  have keeps : CoverageRecordRules.servedKeepsHits = true := by decide
  have loadsKeep : CoverageRecordRules.onlyHitWritesHits = true := by decide
  simp only [production, parse, one, adds, keeps, loadsKeep, ↓reduceIte]
  rw [foldUnion]
  simp [empty]

/-- The order of the record files and of the interpreters in them leaves the record unchanged. -/
theorem recordIgnoresStreamOrder (streams other : List (List Event)) (perm : streams.Perm other) :
    production streams = production other := by
  funext path line
  rw [recordIsUnion, recordIsUnion]
  apply Bool.eq_iff_iff.mpr
  simp only [Measurement.compactCoverageMembership]
  constructor
  · rintro ⟨run, member, hit⟩
    exact ⟨run, (perm.map witness).mem_iff.mp member, hit⟩
  · rintro ⟨run, member, hit⟩
    exact ⟨run, (perm.map witness).mem_iff.mpr member, hit⟩

/-- A test selects a mutant on the lines `span` of `path` exactly when one of its streams hit one of those lines. -/
theorem selectionReadsTheUnion (streams : List (List Event)) (path : Nat) (span : List Nat) :
    span.any (production streams path) = true ↔ ∃ line ∈ span, ∃ events ∈ streams, Event.hit path line ∈ events := by
  simp only [List.any_eq_true, recordIsUnion, Measurement.compactCoverageMembership, List.mem_map]
  constructor
  · rintro ⟨line, inSpan, _, ⟨events, member, rfl⟩, hit⟩
    exact ⟨line, inSpan, events, member, by simpa [witness] using hit⟩
  · rintro ⟨line, inSpan, events, member, hit⟩
    exact ⟨line, inSpan, witness events, ⟨events, member, rfl⟩, by simpa [witness] using hit⟩

/-- Without any one of the rules, the record loses a line of the union. -/
theorem everyRuleKeepsTheUnion :
    parse false true true true [[.hit 0 1], []] 0 1 ≠
        Measurement.compactCoverage ([[.hit 0 1], []].map witness) (0, 1) ∧
      parse true false true true [[.hit 0 1]] 0 1 ≠
        Measurement.compactCoverage ([[.hit 0 1]].map witness) (0, 1) ∧
      parse true true false true [[.hit 0 1], [.hit 0 2]] 0 1 ≠
        Measurement.compactCoverage ([[.hit 0 1], [.hit 0 2]].map witness) (0, 1) ∧
      parse true true true false [[.hit 0 1, .load 0]] 0 1 ≠
        Measurement.compactCoverage ([[.hit 0 1, .load 0]].map witness) (0, 1) := by
  decide

/-- `parse` declares one record before the stream loop, applies every record of every stream to it, and returns it. -/
theorem oneRecordForAllStreamsIsSourceBound : CoverageRecordRules.oneRecordForAllStreams = true := by decide

/-- `_served` creates the entry of a path only when the record has none. -/
theorem servedKeepsHitsIsSourceBound : CoverageRecordRules.servedKeepsHits = true := by decide

/-- The `hit` handler serves its path and sets its line in the hits of the entry. -/
theorem hitAddsItsLineIsSourceBound : CoverageRecordRules.hitAddsItsLine = true := by decide

/-- The `seen` and `blind` handlers only clear the trace of the entry that `_served` returns.
The rest of the module names neither the served map nor the hits. -/
theorem onlyHitWritesHitsIsSourceBound : CoverageRecordRules.onlyHitWritesHits = true := by decide

end CoverageRecord
