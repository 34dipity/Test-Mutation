---
status: proposed
date: 2026-12-22
---

# Suppress mutants from the configuration file

## Context

A [suppression comment](fail-the-run-on-a-malformed-or-unused-suppression.md) covers one place in the source.
A reason that holds for whole files, such as generated code, needs a comment at every place.

## Decision

Each entry of the list setting `suppress` has the form `GLOB (MUTATOR, ...): REASON`, and every part is required.
The setting works on the command line, in the file, and in a library call, and a nearer layer replaces the list.
A comment takes precedence over an entry, and a later entry over an earlier one.
An unknown mutator, a glob without a source file, or an entry that covers no mutant stops the run.
A run judges an entry only when it analyzed every file of the glob.

## Alternatives

A TOML table for each entry reads better, but no command-line option could express it.
`source-exclude` hides every mutant of a file.

## Consequences

An entry covers all lines of its files, so a single line still needs a comment.

## Confirmation

`t/unit/configured-suppression.t` and `t/e2e/configured-suppression.t` refuse broken and unused entries and keep the order of precedence.
Revisit when projects need line ranges or groups of mutators.
