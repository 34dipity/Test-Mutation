---
status: proposed
date: 2027-01-01
---

# Keep decisions in a pure core behind ports

## Context

No check states which of the 95 modules may read a file, the clock, or a process.
`Test::Mutation::Runner` holds 50 effects beside its decisions.

## Decision

`xt/architecture.toml` declares each module in one layer by its role.
The core uses the core alone and holds no effect or lasting state.
Adapters read the world, and the shell orders both.
The map lists each finding of today as a departure with the condition that ends it.
`xt/architecture.t` fails on an unlisted finding and on a listed one that no longer occurs.

## Alternatives

Review alone has held no layer.
A map of today's layers calls a decision with one read an adapter, which may then gain any effect.
A namespace for each layer renames 95 modules before the first release.

## Consequences

Sixteen modules of the core hold the 66 listed findings, and each extraction removes entries.
The gate reads no effect behind a method call, so a pass proves no purity.

## Confirmation

The gate rejects a fixture for each rule.
Reconsider the map for a rule on cycles when no departure remains.
