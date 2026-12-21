---
status: proposed
date: 2026-12-21
---

# Check the interpreter matrix on the hosted release gate

## Context

The [local release gate](check-the-release-locally-before-publishing.md) ran the pull-request interpreter matrix in emulated containers for about 80 minutes.
Its shim measurement took another 35 minutes in series.
Hosted runners for this public repository run the matrix natively and in parallel.

## Decision

The hosted release gate calls the pull-request check workflow on the exact candidate, and its verified output waits for that call.
The local release gate drops the interpreter matrix, while the pre-push check keeps it.
The local shim measurement runs its three interpreters in separate bounded containers at once.

## Alternatives

Keeping the matrix local repeats a hosted check under emulation.
The pull-request run of a release proposal checks a merge commit instead of the candidate.

## Consequences

A release depends on the hosted gate for interpreter coverage.
The shim measurement uses up to six processors and 3 GiB.

## Confirmation

Workflow tests reject a hosted gate without the candidate check and a check workflow that ignores the requested commit.
The launcher test rejects a serial shim measurement and an unnamed failure.
Reconsider when hosted runners stop being free for this repository.
