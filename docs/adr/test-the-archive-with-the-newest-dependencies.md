---
status: proposed
date: 2026-12-25
---

# Test the archive with the newest dependencies

## Context

`cpanm` installs the newest modules and runs the tests of the archive.
The project checks used pinned modules, so they all passed while a parser release of the previous day broke every installation.

## Decision

`verify-install` installs the newest dependencies without their tests, then runs the tests of the archive.
The local release gate runs it on macOS, and the hosted gate repeats it on Linux just before the publication.
The hosted gate uploads the archive first, so new code from a dependency can't change it.
On Windows the installation skips the tests, because the component tests run beside it.

## Alternatives

Updating the pinned modules before each release misses every later change.
An upper bound in the requirements conflicts with distributions that need a newer parser.

## Consequences

An incompatible dependency stops the publication until a repair.
A dependency released after the publication can still break the installation.

## Confirmation

The installation check requires a report of the tests that the installer ran.
A workflow test requires the hosted installation after the upload.
Revisit when a dependency breaks a published archive.
