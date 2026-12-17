---
status: proposed
date: 2026-12-17
---

# Treat the configuration modules of the interpreter as core

## Context

On portable Strawberry Perl, `Config` loads `Portable` from the vendor library, and `Portable` reads `portable.perl`.
`lib`, `Errno`, and `B::Deparse` load `Config`, so most compilations showed a read and kept unknown inputs.

## Decision

Before the baseline, the driver starts the selected interpreter once and loads `Config`.
It lists the modules that `Config` adds from the core and vendor libraries.
The shown read of a listed module leaves the inputs known.

## Alternatives

Loading `Config` in the observer recorded modules that only the observer loaded.
Keeping the read leaves reuse, same-code exclusion, and shard merges unavailable on a portable Perl.

## Consequences

The run key omits the files that listed modules read, such as `portable.perl`.
A module that `Config` loads from another directory keeps its read.
Each run starts one more interpreter.

## Confirmation

`t/unit/compile-reads.t` covers both directories, and a portable Perl reuses each verdict.
Revisit if a listed module reads a file that changes a compilation.
