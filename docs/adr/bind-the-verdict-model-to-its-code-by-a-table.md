---
status: proposed
date: 2027-01-02
---
# Bind the verdict model to its code by a table

## Context

The theorems about skipped tests hold for a Lean model, so a check must compare the model with the Perl code.
The proof gate compared quoted statements with the source text.
A refactoring that kept every verdict failed that gate, and a wrong verdict failed only at the release.

## Decision

The model specifies the verdict rules.
Lean prints what the model does for a finite set of states and observations, and the repository holds the table.
The proof gate refuses a table that differs from the model.
A unit test runs the Perl code on every row.

## Alternatives

Generated Perl would need no comparison, but it would replace a readable module.
Quoted statements still bind the other modules, whose effects surround their rules.

## Consequences

A changed rule needs a changed model and a printed table.
The table leaves out the sentences of a verdict, which other unit tests check.

## Confirmation

The unit test refuses the eighteen edits that the quoted statements refused.
Revisit when a rule reads values that no finite table represents.
