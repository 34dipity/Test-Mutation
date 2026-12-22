---
status: proposed
date: 2026-12-22
---

# Print a saved report as Markdown or SARIF

## Context

A pull request comment needs Markdown, and GitHub code scanning reads the [Static Analysis Results Interchange Format](https://docs.oasis-open.org/sarif/sarif/v2.1.0/sarif-v2.1.0.html) (SARIF).
A measurement can take hours, so another form must not repeat it.

## Decision

`mutation report` reads a published `mutation.json` and prints the chosen form on standard output.
A SARIF log holds one result for each undetected change and each timeout, with the mutator as its rule.
Its paths start from the root of the checkout on GitHub Actions and from the project elsewhere.
The log names no directory of the machine.

## Alternatives

`run` could publish every form.
Each file would then join the [locked transaction](publish-report-formats-as-one-locked-transaction.md), although most runs need neither form.

## Consequences

A form shows only what the saved report keeps.
The log leaves out suppressed mutants, although SARIF can mark a result as suppressed.

## Confirmation

`xt/sarif-schema.t` validates the logs with the pinned OASIS schema.
`t/contract/saved-report.t` prints each form through the command.
Revisit when a reader needs a fact that the saved report lacks.
