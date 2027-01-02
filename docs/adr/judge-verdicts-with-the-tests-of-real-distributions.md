---
status: proposed
date: 2027-01-02
---

# Judge verdicts with the tests of real distributions

## Context

The [self-measurement](require-complete-self-mutation-results.md) shows that the unit tests notice a changed statement.
It can't show that a verdict is right, because a surviving mutant that the tool reports as `Killed` raises the score.
The expected scores of real distributions come from earlier runs of the tool, so they repeat its mistakes.

## Decision

The tests of a distribution confirm or refute each verdict about its mutants.
For each mutant, the harness changes a fresh copy of the distribution and runs the tests without the tool.
A contradicted verdict or a missing answer fails the gate.
The self-measurement remains the measure of the unit tests.

## Alternatives

Another mutation tool makes other mutants, so its verdicts answer other questions.
A sample costs less, but the complete check takes minutes.

## Consequences

The release gate runs each killing test again and the whole test suite for each other mutant.
No test answers for a `CompileError`, so the table lists those mutants.

## Confirmation

`xt/plain-tests.t` refuses one false verdict of each kind.
Reconsider the decision when the table needs a distribution whose tests fail at random.
