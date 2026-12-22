---
status: proposed
date: 2026-12-22
---

# Run heavy checks locally

## Context

A pull request started twelve hosted jobs that took twenty minutes.
The [local release gate](check-the-release-locally-before-publishing.md) repeated most of their work.

## Decision

The hosted check runs one job with fast tests and two audits.
The pre-push check runs all other tests and the interpreter matrix without emulation, two versions at a time.
The shim measurement runs one built image in three bounded containers at once.
The release gate repeats them and tests the candidate commit and its archive on a Windows machine.
`TEST_MUTATION_WINDOWS_COMMAND` names the command that reaches the machine, so the repository names no machine.
The hosted release gate compares its archive with the commit and installs it on Linux.

## Alternatives

Hosted matrices are free, but every merge waits for the slowest job.
Sharding repeats the setup in each shard.

## Consequences

A release needs a Mac and a reachable Windows machine.
Only the hosted job and installation use x86-64, so a fault there can reach `main`.

## Confirmation

Workflow tests reject a second pull request job.
Launcher tests reject a missing command, a failed remote check, and uncommitted content.
Reconsider when the hosted job exceeds five minutes.
