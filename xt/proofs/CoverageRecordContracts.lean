import CoverageRecord

open CoverageRecord

example (streams : List (List Event)) (path line : Nat) :
    production streams path line = Measurement.compactCoverage (streams.map witness) (path, line) :=
  recordIsUnion streams path line

example (streams other : List (List Event)) (perm : streams.Perm other) :
    production streams = production other :=
  recordIgnoresStreamOrder streams other perm

example (streams : List (List Event)) (path : Nat) (span : List Nat) :
    span.any (production streams path) = true ↔ ∃ line ∈ span, ∃ events ∈ streams, Event.hit path line ∈ events :=
  selectionReadsTheUnion streams path span

example :
    parse false true true true [[.hit 0 1], []] 0 1 ≠
        Measurement.compactCoverage ([[.hit 0 1], []].map witness) (0, 1) ∧
      parse true false true true [[.hit 0 1]] 0 1 ≠
        Measurement.compactCoverage ([[.hit 0 1]].map witness) (0, 1) ∧
      parse true true false true [[.hit 0 1], [.hit 0 2]] 0 1 ≠
        Measurement.compactCoverage ([[.hit 0 1], [.hit 0 2]].map witness) (0, 1) ∧
      parse true true true false [[.hit 0 1, .load 0]] 0 1 ≠
        Measurement.compactCoverage ([[.hit 0 1, .load 0]].map witness) (0, 1) :=
  everyRuleKeepsTheUnion

example : CoverageRecordRules.oneRecordForAllStreams = true := oneRecordForAllStreamsIsSourceBound
example : CoverageRecordRules.servedKeepsHits = true := servedKeepsHitsIsSourceBound
example : CoverageRecordRules.hitAddsItsLine = true := hitAddsItsLineIsSourceBound
example : CoverageRecordRules.onlyHitWritesHits = true := onlyHitWritesHitsIsSourceBound

#print axioms CoverageRecord.recordIsUnion
#print axioms CoverageRecord.recordIgnoresStreamOrder
#print axioms CoverageRecord.selectionReadsTheUnion
#print axioms CoverageRecord.everyRuleKeepsTheUnion
#print axioms CoverageRecord.oneRecordForAllStreamsIsSourceBound
#print axioms CoverageRecord.servedKeepsHitsIsSourceBound
#print axioms CoverageRecord.hitAddsItsLineIsSourceBound
#print axioms CoverageRecord.onlyHitWritesHitsIsSourceBound
