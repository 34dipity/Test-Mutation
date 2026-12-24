---
status: proposed
date: 2026-12-17
---

# Leave compiler inputs unknown only for a read that the code shows

## Context

Reuse, detector trials, and [shard merges](conclude-shard-observations-in-inventory-order.md) need identified compiler inputs.
A version line leaves them unknown, and [issue 189](https://github.com/34dipity/Test-Mutation/issues/189) gives the counting method.
The run key binds the project, test libraries, and environment.

## Decision

Bind a compilation when compile-time code and the same-file subs that it calls show no reading builtin, `chdir`, `$^C`, or [deparser check](record-compiler-inputs-before-loading-the-deparser.md).
Assume that a sub of another file, a sub run through a reference, `AUTOLOAD`, `DESTROY`, and a string that `eval` runs read no unbound file that changes.
Compare compiled code for plain declarations alone.

## Alternatives

Keeping the rule binds 0 of 89 compilations.
Refusing evaluated strings binds 1, and refusing unlisted phase statements binds 2.
Reading only the measured source binds 88 and misses loaded modules.
Comparing every bound source ignores a URI 5.40 survivor.

## Consequences

The decision binds 87 of 89.
The accepted cost is a verdict that outlives a changed unbound file until a sampled recheck disagrees.

## Confirmation

The corpus gate counts reused verdicts and merges two shards.
Tests cover embedded phases and redirected reads.
Revisit when a report shows a stale verdict.
