---
status: proposed
date: 2026-12-23
---

# Hold names in file system bytes and report characters

## Context

[Perl opens a file by the bytes of its name](https://perldoc.perl.org/perlunicode#When-Unicode-Does-Not-Happen).
The cache, the configuration file, and a saved report return characters.
A run that mixed both forms opened another file and garbled its reports.

## Decision

Hold each name in the bytes of the file system from selection to verdict.
Convert a name where the driver reads it from the cache, the configuration file, or a report.
Match a name from Git with a listed file by path, or by device and inode.
Write each sentence, report, and event in characters.

## Alternatives

[Decoding each input](https://perldoc.perl.org/perlunitut) is the usual rule for text.
A name on Linux can hold bytes outside UTF-8, so decoding it can lose the file.

## Consequences

Each new store, report, and message needs a conversion.
A name in a run needs `NativePath::text` before it joins a sentence.

## Confirmation

Repeat a run in a project with `lib/café.pm` on Linux, macOS, and Windows.
Compare each report with the report of a name in ASCII.
Reconsider the choice when Perl opens names in characters on every platform.
