---
status: proposed
date: 2026-11-29
---

# Record compiler inputs before loading the deparser

## Context

On portable Strawberry Perl, `Config` loads six distribution modules, and one reads a file.
`B::Deparse`, `lib`, and `Errno` load `Config`.

## Decision

Load the compiler input observer under a generation-specific name using [Perl's compiler interface](https://perldoc.perl.org/O).
It loads `Config` first and counts its modules as part of the interpreter.
Capture the inputs before invoking the selected interpreter's `B::Deparse`.
Publish the bytes after deparsing to exclude modules loaded by the writer.
Syntax-only tasks use Perl's `-c` switch and the same observer.

## Alternatives

Recording the modules of `Config` leaves most inputs unknown on a portable Perl.
A separate syntax check would execute the program's compile-time code twice.

## Consequences

Each comparison uses one interpreter process.
Other modules of the program remain visible.
The run key omits the reads of `Config` modules, such as `portable.perl`.
The driver remeasures comparisons when compile-time code looks for the deparser in `%INC`.

## Confirmation

Compare standard deparser output and diagnostics for valid and rejected programs on the default and an alternate Perl.
Check the record when the program loads `Config` or its own module.
Revisit the load order if the selected Perl produces different code or diagnostics.
