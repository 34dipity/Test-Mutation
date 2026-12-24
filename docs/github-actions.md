# Measure a project on GitHub Actions

This repository is an action that installs `mutation` for one job and measures a project with it.
The following workflow measures the lines that a pull request changed and fails below a score of 80%.

```yaml
name: mutation

on: pull_request

permissions:
  contents: read

jobs:
  measure:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v7
        with:
          fetch-depth: 0
      - uses: shogo82148/actions-setup-perl@v1
      - run: cpanm --installdeps .
      - uses: 34dipity/Test-Mutation@v0.1.0
        with:
          since: origin/${{ github.base_ref }}
          min-score: 80
```

The action runs the first `perl` and `cpanm` of the `PATH`, so an earlier step selects the interpreter.
It runs on the Linux, macOS, and Windows runners of GitHub and needs Perl 5.36 or later and a C compiler.
On Windows, set `distribution: strawberry` for `shogo82148/actions-setup-perl`, because [its default Perl stops when it loads a compiled module](https://github.com/shogo82148/actions-setup-perl/issues/2310).
The modules that it installs stay outside the search path of the measured tests.

## Inputs

Each input is optional.
`directory` names the directory of the project and defaults to the root of the checkout.
`since` names a Git revision and limits the measurement to the lines that changed after it.
The checkout needs that revision, so the workflow fetches the whole history with `fetch-depth: 0`.
`min-score` fails the job at a lower score in percent.
The configuration file of the project holds every other setting.

## Results

The job summary shows the score and counts the undetected changes.
An annotation marks an undetected change on its line, and [GitHub shows ten of them for a step](https://github.com/actions/toolkit/blob/main/docs/problem-matchers.md#limitations).
The complete reports stay in the `mutation-report` directory of the project until the job ends.

A later step can print the report for GitHub code scanning.

```yaml
- if: ${{ !cancelled() }}
  shell: bash
  run: perl -I "$RUNNER_TEMP/test-mutation/lib/perl5" "$RUNNER_TEMP/test-mutation/bin/mutation" report --as sarif > mutation.sarif
```

The action `github/codeql-action/upload-sarif` uploads the file and needs the permission `security-events: write`.
