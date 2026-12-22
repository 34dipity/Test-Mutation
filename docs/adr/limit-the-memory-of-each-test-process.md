---
status: proposed
date: 2026-12-22
---

# Limit the memory of each test process

## Context

A mutant can make a loop allocate until the machine swaps or the kernel kills an unrelated process.
A time limit ends such a test too late.

## Decision

The optional setting `memory-limit` holds for each process of a test.
Linux and macOS start the test under a soft `ulimit -v`, so a nested run with the same limit can start.
A macOS process starts with hundreds of GiB of address space, so the limit counts from the space of the selected Perl.
The [job object](supervise-native-windows-tests-with-job-objects.md) on Windows limits the committed memory of each process.
A test above the limit fails and detects its mutant.
The key of a cached verdict holds the limit.

## Alternatives

A default limit would break tests that need more memory.
Control groups limit a whole process tree, but only Linux has them, and they need delegated rights.

## Consequences

A program that reserves a large address space, such as Node.js, needs a higher limit.
Many processes together can still exhaust the machine.

## Confirmation

`t/e2e/memory-limit.t` exceeds the limit on Linux, macOS, and Windows.
Revisit when the address space of a fresh process varies between starts.
