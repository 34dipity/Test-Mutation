---
status: proposed
date: 2026-12-23
---

# Start the publication from the push to main

## Context

The `release-please` and `cpan` environments admit only `main`, because their secrets can change the repository and publish the distribution.
For each `pull_request` event, GitHub compares the branch rule with [`refs/pull/NUMBER/merge`](https://blog.github.com/changelog/2025-11-07-actions-pull_request_target-and-environment-branch-protections-changes/).
A run for a closed release proposal can't enter either environment.

## Decision

Start the publication from the push of the merge commit.
Find the release proposal by its merge commit in the list of closed release proposals.
Refuse a push that changes the release version without a merged proposal.

## Alternatives

Admitting `refs/pull/*/merge` would open both environments to every branch of the repository.
GitHub [blocks `pull_request_target`](https://docs.github.com/en/actions/concepts/about-actions-policies) in public repositories by default.
A lookup of the pull requests that GitHub associates with the commit can run before the association appears.

## Consequences

Every push to `main` runs the lookup.
A lookup before GitHub lists the merge fails the run, and a rerun recovers it.

## Confirmation

Simulate which jobs each event starts.
Test the lookup with foreign, unmerged, and mismatched pull requests.
Rehearse the publishing credential through a called workflow before a release.
Reconsider the decision if GitHub compares merged pull requests with their base branch.
