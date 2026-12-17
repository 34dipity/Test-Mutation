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

Bind a compilation when compile-time code and the same-file subs that it calls show no reading builtin, `chdir`, `$^C`, or [deparser check](record-compiler-inputs-before-loading-the-deparser.md).
Keep the current rule for every other compilation.
Assume that all other code, `AUTOLOAD`, `DESTROY`, and evaluated strings included, reads no unbound file that changes.

## Alternatives

Keeping the rule leaves all four idle for versioned sources.
Refusing each evaluated string binds 1 compilation.
Reading the phase blocks of the measured source alone binds 88 and misses loaded modules.
Tracing each open covers no native code.

## Consequences

A scan binds 87 of 89 compilations.
A verdict can outlive a change of an unbound file until a sampled recheck disagrees.

## Confirmation

The corpus gate counts reused verdicts and merges two shards.
Keep the tests of embedded phases, redirected reads, and deparser checks.
Revisit when a report shows a stale verdict.
