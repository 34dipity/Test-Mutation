---
status: proposed
date: 2026-12-25
---

# Copy the checkout into the test container

## Context

Most checks run in a Linux container that reads the checkout.
On a Mac, a mounted directory reaches the container through a shared folder.
Under load, opening a file there can fail with `Interrupted system call`.
Perl then reports a module as missing, and a correct candidate fails its check.

## Decision

Copy the checkout into a volume before each container starts, and mount the volume read-only.
The copy holds the files that Git tracks or would add, with their uncommitted changes.
Mount an archive under test as a single file.

## Alternatives

A direct mount starts faster and keeps the failure.
Repeating a failed `open` needs a changed Perl.
An image with the checkout leaves a layer behind after each check.

## Consequences

Each container started about four seconds later in a trial at a load average of 33.
An ignored file, such as a built archive, reaches the container only by name.
Edits during a check no longer reach its tests.

## Confirmation

`xt/local-release-check.t` compares the copy with the checkout and expects a failure after a signal.
Reconsider the copy when shared folders open files reliably under load.
