---
status: proposed
date: 2026-12-22
---

# Pair the changes of two reports by their site

## Context

The identifier of a mutant digests character offsets, so an edit on an earlier line changes it.
A comparison by identifier would call every later change of the file new.

## Decision

`mutation report --compare` pairs mutants by the [site fingerprint](find-the-detector-of-a-moved-mutant-by-its-site.md) of the saved source.
Among equal sites, equal identifiers pair first, and the others pair in the order of the reports.
A change without a partner counts as removed only when the later report measured its whole file.
A mutant without a verdict counts as undecided.
The command refuses an earlier report that covers a part of the project.

## Alternatives

A text diff maps lines across an edited neighbor, but a moved routine loses its pairs.

## Consequences

An edit next to an undetected change breaks its pair, so the change counts as removed and as new.
The changes of a mutator that only the earlier run chose count as removed.

## Confirmation

`t/unit/report-comparison.t` pairs moved and repeated changes and separates unmeasured from removed ones.
Revisit when edited neighbors cause most of the new changes in real comparisons.
