---
status: proposed
date: 2026-12-13
---
# Skip a negation that repeats the swapped keyword

## Context

In void context perl folds the negation of a whole condition into its `if` or `unless`.
The swapped keyword compiles alike, and a detected pair counts twice.
The library has 27305 mutants beside 481 such negations.

## Decision

The analysis marks the token that negates the whole condition of an `if` or `unless` without `elsif` or `else` in void context.
It marks none in a `use` statement or a `BEGIN`, `UNITCHECK`, or `CHECK` block, where a mutant can end the compilation.
It marks none whose operand holds another negation, which perl can keep.
From Perl 5.26, the generator refuses that negation as `same-code` unless a comment suppresses either mutant or their lines differ.

## Alternatives

Compiling each mutant before the tests finds every duplicate at a process each.

## Consequences

Scores can change, and refused negations leave the inventory.
Other duplicates and older Perls keep both mutants, since Perl 5.10 to 5.18 keep some negations.

## Confirmation

`t/shim/compiled-code.t` deparses each shape of `t/unit/condition-twins.t` on every supported Perl.
The discovery oracle compares each refused negation with the mutants of its line.
Reconsider when a Perl from 5.26 compiles a skipped shape apart.
