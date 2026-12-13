---
status: proposed
date: 2026-12-13
---
# Skip a negation that repeats the swapped keyword

## Context

In void context perl folds the negation of a whole condition into its `if` or `unless`.
The swapped keyword then compiles alike, and a detected pair counts twice.
The mutators make 27287 mutants of the library beside 481 such negations.

## Decision

The analysis marks the token that negates the whole condition of an `if` or `unless` without `elsif` or `else` in void context.
It marks none in a `use` statement or a `BEGIN`, `UNITCHECK`, or `CHECK` block, where a mutant can end the compilation.
From Perl 5.26, the generator keeps the swap and refuses that negation as `same-code` unless a comment suppresses either or their lines differ.

## Alternatives

Compiling each mutant before the tests finds all duplicates but costs a process each.

## Consequences

Scores can change, and refused negations leave the inventory.
Other duplicates and runs on older Perl keep both mutants, since Perl 5.10 to 5.18 keep some negations.

## Confirmation

`t/shim/compiled-code.t` deparses each shape of `t/unit/condition-twins.t` on every supported Perl.
The discovery oracle checks that each refused negation compiles like a mutant of its line.
Reconsider when a Perl from 5.26 compiles a skipped shape apart.
