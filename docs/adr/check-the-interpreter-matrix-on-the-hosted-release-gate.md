---
status: proposed
date: 2026-12-21
---

# Check the interpreter matrix on the hosted release gate

## Context

The [local release gate](check-the-release-locally-before-publishing.md) ran the interpreter matrix under emulation for about 80 minutes, and its serial shim measurement took 35.
Free hosted runners run the matrix natively in parallel.

## Decision

The hosted release gate and the merged release proposal call the pull-request check workflow on their exact commit.
The verified output and the tag wait for that call.
The local release gate drops the matrix, while the pre-push check keeps it.
The local shim measurement runs one built image in three bounded containers at once.

## Alternatives

Keeping the matrix local repeats a hosted check under emulation.
The pull-request run of a release proposal checks a merge commit instead of the candidate.

## Consequences

A release depends on hosted checks for interpreter coverage.
The candidate check skips the shared Actions cache.
The shim measurement uses up to six processors and 3 GiB.

## Confirmation

Workflow tests reject a missing or cached candidate check, a check of another commit, and a tag before the check.
The launcher test rejects a serial measurement, an unnamed failure, and a start by tag.
Reconsider when hosted runners stop being free.
