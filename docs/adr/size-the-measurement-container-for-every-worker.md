---
status: proposed
date: 2026-12-21
---

# Size the measurement container for every worker

## Context

The release self-measurement ran 12635 mutants in about six hours with two tests at once in three processors.
The [memory boundary](bound-self-measurement-before-container-memory-exhaustion.md) asks for a new decision when the worker count changes.

## Decision

Give the measurement container six processors and 8 GiB without swap, so the default job count runs five tests in one uncached run.
Each process keeps its 1 GiB address-space limit.
A Lean theorem bound to the launcher keeps the processor count times that limit below the container limit.

## Alternatives

Separate shards would repeat the baseline and can change deparsed package variables, as the [local release decision](check-the-release-locally-before-publishing.md) records.
Keeping three processors keeps the six-hour run.

## Consequences

The measurement occupies twice the processors and memory.
A forking test still shares the container allowance, so a memory event still invalidates the report.

## Confirmation

The proof rules reject a container limit that doesn't exceed the process limit.
The first gate after the change compares every verdict with the previous candidate.
Reconsider when the machine can't spare six processors or a memory event appears.
