# Release the distribution

Merging the release-please pull request into protected `main` authorizes publication.
Review its dated `Changes` entry and the proposed version before merging.
For example, Git tag `v0.1.0` corresponds to Perl version `0.001` and the archive `Test-Mutation-0.001.tar.gz`.
The [push of the merge commit](adr/start-the-publication-from-the-push-to-main.md) starts the `Release proposal` workflow.
The workflow checks the release commit and submits the verified archive to the Perl Authors Upload Server (PAUSE).
It compares the bytes on the Comprehensive Perl Archive Network (CPAN) with the verified archive.
Before publishing the GitHub draft, it also checks that the main package index lists `Test::Mutation` under this version or a newer one.

## Check a branch before pushing

From a clean checkout, run `mise run check-ci`.
The command runs every fast test on the pinned Perl and repeats the driver and shim tests on the other supported Perl versions in Linux containers.
GitHub runs only `mise run check-hosted`, which holds the quickest tests and two audits.
Run `mise run proofs` after a change to a [proved module or its model](measurement-proofs.md).

## Check a change before merging it

Measure the mutants on the lines that a branch changed.

```sh
mise run mutation -- --since origin/main
```

Name a file, or a file with lines such as `lib/Test/Mutation/Pool.pm:100-140`, to measure its mutants instead.
The release check rejects the report of such a selection.

Run `mise run discover-mutants` after a change to a mutator, the reasons in `Test::Mutation::Mutator::Declined`, or the corpus.
The task reads the installed modules, which `mise run check-ci` leaves out.

Set `TEST_MUTATION_WINDOWS_COMMAND` to a shell command that copies the current Git checkout to a new directory on a Windows machine and runs its arguments there.
Then run `mise run check-on-windows`, which tests the committed source and installs its archive on that machine.
The tests include every file that `make test` runs during an installation.
The check runs the code of the branch with the rights of the account on that machine, so review the branch first.
The machine needs Git, Carton, and Strawberry Perl 5.42 as the first `perl` of its `PATH`.
The first check installs the locked modules under `%LOCALAPPDATA%\test-mutation`, and later checks reuse them until `cpanfile.snapshot` changes.

## Check the candidate before merging

Use a separate checkout for the release proposal so you can continue working during the local checks.
The local release gate repeats these checks and runs the Windows check beside them.
A failed connection to the Windows machine stops the gate.
The gate also checks the whole mutation inventory, test coverage, the shim on its oldest interpreters, and real Perl distributions.
For each mutant of a real distribution, it runs the tests of the distribution without the tool and refuses a verdict that they contradict.
After `mise run realworld`, `mise x -- perl xt/bin/realworld-report` lists each contradiction with its source line.
The self-measurement runs in a Linux container with a private PID namespace, no network, and a read-only source bundle.
Run `mise run mutation` for an isolated measurement of the committed source or `mise run discover-mutants` for the isolated corpus checks.
The gate builds the archive and runs `make disttest` with the pinned modules.
It then installs the archive as a user would, with the newest modules from CPAN, and runs its tests again.
The full self-measurement starts after the compatibility, installation, and corpus checks pass.

```sh
git fetch origin release-please--branches--main
candidate_sha=$(git rev-parse FETCH_HEAD)
git worktree add --detach ../Test-Mutation-release "$candidate_sha"
cd ../Test-Mutation-release
mise trust
mise run setup
mise run record-release-check
```

To shorten the measurement, set `TEST_MUTATION_DETECTOR_DIR` to a directory outside the checkout containing earlier JSON reports.
The current measurement runs every original test and checks every mutant.
An earlier detection can only suggest which covering test to try first.
A suggested test that fails ends its mutant as `Killed` before the other covering tests run.
Without the suggestion, two covering tests that exceed a time limit or an output limit end the same mutant as `Timeout`, so a verdict can depend on the directory.
The gate matches an earlier detection by its span, mutator, and replacement within unchanged source lines.
The matching text includes up to two lines on each side and must occur once in each version of the same file.
Between two matches, the gate prefers the same mutant ID.
A mutant without a match takes the suggestion of the same ID.

The recording task sets the `release/local` commit status using your GitHub CLI account.
It runs only on macOS, because the gate installs the archive on its own host.
It refuses a candidate whose `Makefile.PL` names another repository, because CPAN keeps the metadata of a release.
GitHub verifies that the repository account recorded the status.
The hosted release gate requires the recorded status, builds the archive, compares every file in it with the candidate commit, and installs it on Linux.
It repeats the installation with the newest modules, so a dependency that changed after the local check can stop the publication.
The comparison applies the packing rules of `main`, so it can refuse a candidate from before a change of those rules.
A merged release proposal passes the pull request check before release-please creates its tag.
A push that changes the release version without a merged release proposal fails.
A release proposal with changed content needs a fresh local check.
Another push to `main` rewrites the proposal, so wait for its `Release proposal` run before you check or merge the proposal.
Run the hosted checks with the candidate commit and its expected Perl version before merging.

```sh
gh workflow run release-credentials.yml --ref main
gh workflow run release-gate.yml --ref main -f source_sha="$candidate_sha" -f version=0.001
```

The credential check confirms that the release-please GitHub App can read the repository.
For PAUSE it passes the token to a called workflow, as the publication does.
The called workflow compiles the release commands of the publication.
It then checks token delivery, local token format, the public `YASUNOBU` account, and indexing permissions for `Test::Mutation`.
PAUSE authenticates the token only during submission.
Both jobs run under the condition of the publication, so a skipped job shows that GitHub would skip the publication too.

## Renew credentials

The Doppler project `test-mutation` stores `GITHUB_APP_CLIENT_ID` and `GITHUB_APP_PRIVATE_KEY` in the `release_please` config and `PAUSE_TOKEN` in the `cpan` config.
The GitHub environments `release-please` and `cpan` each use a read-only `DOPPLER_TOKEN` for the corresponding config.
Before the upload token expires, sign in to PAUSE as `YASUNOBU`, select **Generate a New Token**, and replace `PAUSE_TOKEN` in the publishing config.
Run the credential check after rotation.
The repository admits one commit of the Doppler action, and GitHub starts no release job with another commit.
Before merging an update of the action, add its new commit to the Actions settings of the repository.

## Recover an interrupted submission

Use the `Release proposal` run of the merge commit and the archive attached to its GitHub draft.
The attached `.sha256` file claims the archive digest, and a `.submission` file records a request that may have reached PAUSE.
Without a `.submission` file, rerunning the failed job resumes the claim and submits the archive once.
When the `.submission` label records a definite rejection or an unsent request, rerunning the job removes the file and permits one corrected attempt.
For any other `.submission` file, rerunning the failed job sends no request.
It compares the digest of the public bytes with the original digest and checks the main package index.
The index holds one version of `Test::Mutation`, so a rerun after a newer release accepts the row of that release.
GitHub then keeps the label for the newest release on the higher version.
A rejection or unsent request whose label write failed stays an unconfirmed submission, and the submit step's log shows the PAUSE result.
The [publication adapter](../xt/release-publish/README.md) describes the reconciliation exit codes.

While a retained `.submission` file waits for the public archive, sign in as `YASUNOBU`, check the acknowledgement email, and inspect **Repair a Pending Upload**.
Wait for an accepted upload to reach the mirror and the CPAN Index, then rerun the failed job.
If the status is unclear, ask the PAUSE administrators whether PAUSE accepted the exact filename.
If they confirm PAUSE received no submission, download the archive and its checksum from the draft.
Verify the checksum in the download directory with `shasum -a 256 -c Test-Mutation-0.001.tar.gz.sha256` for the example version.
An authorized maintainer can then submit the verified archive once through **Upload a file to CPAN**.
The workflow learns of a manual upload only from CPAN, so wait until the public archive and the CPAN Index show it.
Then run `gh run rerun "$merge_run_id" --failed` to confirm the public digest and finish the GitHub release.
Keep the tag and the draft's archive, checksum, and submission files intact throughout recovery.
