---
status: proposed
date: 2026-12-22
---

# Write run events as JSON Lines

## Context

An editor or a dashboard can't follow a run from the text on standard error.
The saved report appears only after the last mutant.

## Decision

The flag `events` writes each [event of the run](report-progress-as-events-of-named-phases.md) as one JSON object per line to `events.jsonl` in the report directory.
A line holds the event, the time, and plain facts, and it holds no source text.
The file opens when the unmodified tests start, so a refused run leaves the earlier file.
It stays outside the [report transaction](publish-report-formats-as-one-locked-transaction.md), because readers follow it during the run.

## Alternatives

A socket needs a reader before the run starts, or it loses events.
Events on standard output would mix with the report of the run.

## Consequences

The names of events and facts become a public interface, so later releases only add to them.
Two runs with the same report directory overwrite each other's file.

## Confirmation

`t/unit/report-events.t` compares each line with the documented facts, and `t/e2e/run-events.t` reads the file of a real run.
Revisit when a reader needs to steer the run.
