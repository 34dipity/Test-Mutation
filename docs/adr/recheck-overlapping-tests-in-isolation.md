---
status: proposed
date: 2026-11-26
---
# Recheck overlapping tests in isolation

## Context

Concurrent tests can fail when they compete for a port, file lock, or database.

## Decision

Apply the project's `testrules.yml` through the scheduler used by `prove`.
When an original test fails in parallel and passes alone, repeat the suite in separate directories.
Keep the requested jobs if the copies pass, and use one job otherwise.

Start the first waiting mutant whose first test isn't running, and overlap a test only when none is left.
Repeat an overlapping failure or timeout in a fresh slot while other invocations of the test wait.
If the repeat passes, report the conflict and serialize later invocations of that test.
An independent reproducible failure can still detect the mutant.

## Alternatives

Serial execution delays independent tests.
Accepting the first failure can blame a mutant for an unavailable shared resource.
Inventory order made repeats a third of the project's test runs.

## Consequences

A contested failure costs one verification.
Reconsider serialization when differently named tests contend.
`t/testrules.yml` runs unit and shim tests before nested measurements, so focused assertions catch broken compiler transitions first.

## Confirmation

Tests cover start order, local directories, an external lock, independent assertions, and suite order.
