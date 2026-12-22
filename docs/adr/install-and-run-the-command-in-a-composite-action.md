---
status: proposed
date: 2026-12-22
---

# Install and run the command in a composite action

## Context

A project on GitHub Actions has to install the command and its modules before each measurement.
Modules in the library of the project can change what its tests load.

## Decision

`action.yml` is a composite action with one step in the `perl` of the `PATH`.
`cpanm` installs the checked-out release into a directory of the action, and only the driver searches that directory.
The inputs `directory`, `since`, and `min-score` become options, and the configuration file holds every other setting.
The program reads the inputs from the environment, so no input becomes code.

## Alternatives

A container action would pin every tool, but it runs on Linux only and hides the interpreter of the project.
A reusable workflow would need a second way to select Perl and to install the modules of the project.

## Consequences

Each job compiles the prerequisites again.
An earlier step has to supply `cpanm`, and the action names the missing program.

## Confirmation

`xt/github-action.t` runs the program with a substitute for `cpanm`.
The workflow `check-action.yml` measures a small project after a change of the action.
Revisit when the installation takes longer than most measurements.
