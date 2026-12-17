---
status: proposed
date: 2026-12-17
---

# Leave compiler inputs unknown only for a read that the code shows

## Context

[Shard observations](conclude-shard-observations-in-inventory-order.md) need identified compiler inputs for reuse, detector trials, and merges.
A version line leaves them unknown, and [issue 189](https://github.com/P4suta/Test-Mutation/issues/189) counts 0 of 89 compilations as bound.
The run key binds the project, test libraries, and environment.

## Decision

Bind a compilation when compile-time code and the same-file subs that it calls show no reading builtin, `chdir`, `$^C`, or [deparser check](record-compiler-inputs-before-loading-the-deparser.md).
Assume that other code, such as an evaluated string, reads no unbound file that changes.
Compare compiled code for plain declarations alone.

## Alternatives

Keeping the rule leaves versioned sources without reuse and merges.
Refusing each evaluated string binds 1 compilation.
Reading phase blocks of the measured source alone binds 88 and misses loaded modules.
Comparing every bound source ignores a survivor of URI 5.40 behind an environment variable of one test.

## Consequences

A scan binds 87 of 89 compilations.
A verdict can outlive a change of an unbound file until a sampled recheck disagrees.

## Confirmation

The corpus gate counts reused verdicts and merges two shards.
Keep the tests of embedded phases and redirected reads.
Revisit when a report shows a stale verdict.
