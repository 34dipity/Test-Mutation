---
status: proposed
date: 2026-12-13
---
# Try the recorded detector first

## Context

After a module changes, a cached run measures its mutants again in path order, though the store names each detector.

## Decision

When a stored `Killed` verdict no longer matches its key, the runner first runs its detector alone if that test is eligible.
A trial that doesn't kill starts the normal order.
A trial verdict gets its own key with a trial mark and the detector facts.
Only runs with `detector-trials` on reuse it.
`--mutant` reads no store and tries nothing.

## Alternatives

Under the normal key, a run without trials would reuse `Killed` where its own order gives `Timeout`.
The status quo runs every covering test.

## Consequences

With trials on, `Timeout` or `NoVerdict` can become `Killed`, so a status or detector can depend on the store.
Runs with trials off don't depend on it.
The report counts trials, their kills, and the tests ahead of each killing detector.

## Confirmation

`t/e2e/detector-trials.t` and `reusedVerdictEqualsMeasurement` with its counterexamples check the rule.
Reconsider when a regression run shows more than one trial for a mutant.
