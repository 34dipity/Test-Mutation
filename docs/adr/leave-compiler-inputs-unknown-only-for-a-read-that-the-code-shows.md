---
status: proposed
date: 2026-12-17
---

# Leave compiler inputs unknown only for a read that the code shows

## Context

[Shard observations](conclude-shard-observations-in-inventory-order.md) need identified compiler inputs for reuse, detector trials, code comparison, and merges.
A version line leaves them unknown, and [issue 189](https://github.com/P4suta/Test-Mutation/issues/189) counts 0 of 89 compilations as bound.
The run key binds the project, the test libraries, and the environment.

## Decision

Bind a compilation when compile-time code and the same-file subs that it calls by name show no reading builtin.
Keep the current rule for a compilation that shows one.
Assume that every other sub, `AUTOLOAD` and `DESTROY` included, and every evaluated string read no unbound file that changes.

## Alternatives

Keeping the rule leaves all four idle for versioned sources.
Refusing each evaluated string binds 1 compilation.
Reading the measured source alone binds 88 and misses phase blocks of loaded modules.
Tracing each open covers no native code.

## Consequences

A scan binds 85 of 89 compilations.
A verdict outlives a change of a file that such code read.

## Confirmation

Count reused verdicts and merge two corpus shards.
Keep the tests of embedded phases and redirected reads.
Revisit when a report shows a stale verdict.
