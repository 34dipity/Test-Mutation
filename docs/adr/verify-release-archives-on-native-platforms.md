---
status: proposed
date: 2026-12-02
---

# Verify release archives on each native platform

## Context

Release archives must install on Linux, macOS, and Windows.
The shared Linux-container task can't validate macOS or Windows.

## Decision

The hosted release gate runs `verify-install-linux` in the private Linux container, then uploads its archive as an immutable Actions artifact.
The [local release gate](run-heavy-checks-locally.md) runs `verify-install` on macOS and on a Windows machine.
Both gates build the archive from the candidate commit, and the hosted gate compares every published file with that commit.
Outside the container, the installation [tests the archive with the newest dependencies](test-the-archive-with-the-newest-dependencies.md).
The probe checks installed module origins, command, and API behavior.

## Alternatives

Hosted macOS and Windows jobs install the published bytes, but they repeat the local checks.
Duplicated commands can drift from the shared archive contract.

## Consequences

macOS and Windows install the published files from another archive.

## Confirmation

Reject a release workflow unless verification reads the artifact by ID, SHA-256, and commit.
Require each native check to skip dependency tests and exercise the installed driver.
Record the local result only on macOS.
Revisit when a platform fault passes the local checks.
