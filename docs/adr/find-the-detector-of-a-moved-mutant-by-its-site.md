---
status: proposed
date: 2026-12-13
---
# Find the detector of a moved mutant by its site

## Context

[Detector trials](try-the-recorded-detector-first.md) read the stored verdict by mutant identifier, which digests character offsets.
An edit on an earlier line hides every stored detector of the module, and a survivor never tries the test that changed.

## Decision

A stored verdict keeps a site fingerprint: the path, mutator, replacement, and text of the lines around the change without indentation.
A mutant without its own verdict tries the detector that every stored `Killed` verdict with its fingerprint names.
A stored `Survived` verdict keeps the facts of its covering tests, and the earliest new or changed covering test runs first.
The fingerprint and facts only choose a trial, so the store format keeps its version.

## Alternatives

Offset-free identifiers would collide for equal sites and change every identifier in reports and `--mutant`.

## Consequences

Survivor records grow by one digest per covering test.
A wrong guess costs one test run.

## Confirmation

`t/e2e/detector-trials.t` moves a module, adds and changes tests for a survivor, and covers a fingerprint with two detectors.
Reconsider when the store grows past the size of its reports.
