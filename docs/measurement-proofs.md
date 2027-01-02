# Verify shard results, prepared work, the score gate, capture signals, and POSIX process ownership

Run `mise run setup`, then `mise run proofs`.
The command reads the Perl source, checks the theorems with Lean 4.34.1, and replays them with the kernel.
The verifier runs in a container with two processors and 2 GiB of memory.

## Shard results

Start with one ordered inventory, a positive shard count, and identical observations for each mutant.
`Select::resolve` computes `position % width` to choose a shard.
`Merge::merge` reads one entry from each shard in turn and checks the resulting identifier sequence.
The proof reconstructs the entire list even when the last row has gaps or some shards are empty.
Applying the shared verdict function to the reconstructed list gives the same result as applying it to the original list.

The Perl source supplies the shard predicate and the admission guard used in the proof.
The source check follows the part number through ordering and interleaving to the shared verdict function.
The merge tests exercise report validation, compiler inputs, and the first representative of identical compiled code.

## Prepared work

Each admitted mutant occupies a slot until the runner publishes its result.
An isolated retry keeps the slot, and confirmation can hold the first verdict while it obtains a second.
For any sequence of admissions, retries, confirmations, publications, and interruptions, at most `jobs` slots hold at most `2 × jobs` logical verdict states.
Two simultaneous confirmations reach the bound for two jobs.
Native tests measure process lifetime, the behavior of the filesystem, and recovery after interruption.

## Cache verification

Cached runs select consecutive windows from a sorted identifier ring.
For a stable inventory and generation, the windows cover every identifier within one rotation.
The store reads reusable verdicts and their generation from one SQLite transaction snapshot.
Verification start rechecks the snapshot generation before sampling or publishing an event.
Changed content sends every cached verdict to a cache-free queue.
An interrupted verification reuses its pending sequence, token, generation, and identifiers.
Agreement requires one observation for every selected identifier and a matching pending token and generation.
A duplicate, unknown, missing, or mismatching observation prevents cached verdict publication.
A mismatch invalidates the verdicts, baseline, build command, and pending sample in one immediate transaction.
A late mismatch for the same generation dominates an earlier agreement.
A stale result leaves replacement content unchanged.
Rollback restores the prior logical state.
An interrupted transaction publishes no partial state.

The source rules bind the generation to canonical verdict, baseline, and build bytes read with the reusable verdicts.
They also bind snapshot checks, token identity, pending-state checks, immediate transactions, atomic invalidation, rollback, observation validation, and cache-free retry to the Lean transition model.
The checker rejects counterexamples for split snapshots, cross-generation starts, ignored stale starts, incomplete agreement, delayed mismatch, stale completion, split invalidation, and failed rollback.

The model treats generation digests and verification tokens as opaque identities.
Digest equality assumes collision resistance.
SQLite transaction isolation, rollback, and durability remain implementation properties checked by integration tests rather than proved by Lean.

## Cache reuse

A cached verdict replaces a test run only when its recorded key equals the key of the current inputs.
The Lean model follows `_verdict_key`, `_reused_entry`, `_save_observation`, `_original_key`, and `Key::digest`.
For equal inputs, a reused verdict equals the verdict of a rerun.
A NoCoverage verdict has a key only without covering tests, so its saving run and its reuse both have an empty test list.
Tests that never loaded the mutant would otherwise leave the reason `not-loaded` and their count, which a rerun without them reports as `unreached` and zero.
A Killed key covers the tests through the first detector in run order, so a later test can change without a rerun.
Cached runs turn off detector hints, so the run order equals the keyed test order.
Each digest part carries its length, so equal framed bytes give equal part lists.

A detector trial runs the test that a stored `Killed` verdict names before the other covering tests.
`_trial_key` keys a trial verdict by the mutation, a trial mark, the detector, and the facts of the detector.
`reusedVerdictEqualsMeasurement` shows that a reused verdict equals the measurement that saved it on the current inputs.
A normal verdict equals the normal order, and a trial verdict equals a trial of its detector.
A run with trials on can therefore reuse a normal `Killed` verdict whose detector a fresh trial would run alone, with another test count.
`trialsOffReuseEqualsMeasurement` shows that a run with trials off reuses only verdicts that equal its own fresh measurement, whatever detector the store records.
Both theorems hold for every choice of detector, so the fingerprint of a moved site and the test facts of a survivor only choose which test runs first.

The proof states these premises as hypotheses that Lean doesn't check.
Test outcomes are deterministic for equal run inputs, mutation, test inputs, and compiler inputs.
Cache verification reruns a rotating sample of reused verdicts and invalidates the cache on a mismatch.
SHA-256 is collision resistant, and distinct tests give distinct name parts.
The key covers every input that a test outcome reads.
`_original_key` refuses a test that loads a path outside the run sources or lacks a digest.
Reuse compares recorded compiler inputs and refuses a record without them when the mutated file may read at compile time.
A file that `_may_read_at_compile_time` clears reads no compiler inputs, and the answer depends only on the mutation.
Code that runs while Perl compiles or loads a file reads a changing file outside the record only where `shows_compile_read` finds the name of a read.
The premise covers the code that the function leaves out: subs of other files, the callbacks that they call, `AUTOLOAD`, `DESTROY`, and evaluated strings.
A Killed verdict depends only on the tests through its detector.
The model's verdict stands for the deterministic record fields, so the reused duration stays outside the claim.

The checker rejects counterexamples that store NoCoverage with covering tests, skip the key comparison, or skip compiler inputs.
It also rejects keys without test facts, test facts without run inputs, and Killed keys through every test.
Counterexamples with detector hints under the cache, unframed digest parts, or an unmarked detector key fail as well.
So do a trial verdict saved under a normal key, trial reuse with trials off or an ineligible detector, and a trial key without the facts of its detector.

## Score gate

`Outcome::of` decides interruptions, failing original tests, invalid mutants, and problems before the verdicts.
A passing run has none of those facts and no unfinished verdict.
The gate reads each timeout both ways.
A passed gate meets the threshold with every timeout counted as undetected, and a failed gate misses it with every timeout counted as detected.
Any other gated result is inconclusive.
A merge without its own threshold applies the threshold of every report or refuses the reports.
The merge theorem reuses the shard result above, so the merged counts equal the counts of the whole run.
The theorem still assumes that the other facts agree, because the merge combines them from the reports.

The source rules bind the order in `Outcome::of`, each early outcome in `Outcome::_early_outcome`, the unfinished check, both bounds in `Outcome::_bounds`, the role of `Timeout` in the status table, the gate order, and the floor check in `Merge::merge`.
The checker rejects counterexamples that reorder the early outcomes, measure an interrupted or unfinished run, or count a timeout on one side only.
It also rejects a failure read from the score, a passed undecided gate, and a merge that drops or ignores a disagreeing threshold.

The model compares exact fractions.
The Perl code compares the same quotients as floating-point numbers, so a bound within one unit in the last place of the threshold can compare as equal.

## Bounded capture signals

The capture helper treats a reported signal as an edge-triggered request.
It records the request before delivery and suppresses the same signal while the observation remains active.
An undefined observation clears the latch and permits a later request.
The source check binds the observation, latch, delivery order, and shared drain state to the model.
The Lean model proves one delivery for a stable observation and a new delivery after clearing.
Counterexamples that repeat a stable request or fail to clear the latch must fail the corresponding theorem.

## Test output buffers

The pool reads each test in pieces of at most `CHUNK_BYTES`, and its TAP reader keeps the unfinished line between pieces.
`_take` checks a line when it ends, and `_bounded` checks the unfinished line at the end of each piece.
The Lean model reads a stream as bytes and newlines, and proves that this lazy check equals a reader that stops at the first byte past the bound.
Every way to cut one stream into pieces therefore leaves the same reader, and its unfinished line never passes `held_bytes`.
The pool keeps two stream tails of `KEPT_BYTES`, the unfinished line and the open YAML block of at most `held_bytes` each, and a digest line of at most `CHUNK_BYTES` for each test.
With the default of one test fewer than its processors, the tests of the self-measurement keep less than its 1 GiB address space.
The measurement container holds more memory than its processors times that address space.
The source rules bind these checks and constants, and the case that ends a test with a TAP verdict as overflowed.
Counterexamples remove each check, raise the bound to 256 MiB, or keep an overlong test running, and must fail the corresponding theorem.

The model counts the bytes of the strings that the pool keeps between reads.
The copies that Perl makes inside one read, and the size of its scalars, are outside the model.
A task that the pool captures keeps its whole output and is outside the bound.

## POSIX process ownership

The driver sends termination requests over a private socket.
The supervisor calls `setsid` before starting the command.
Before releasing the command, the supervisor verifies that the command leads its own process group inside the new session.
On the portable POSIX path, the supervisor sends `SIGTERM` to the group while the command still belongs to it.
Forced cleanup sends `SIGKILL` to the original group before reaping the command, even when macOS can no longer look up the exited leader.
If group delivery can't confirm a signal to the command, forced cleanup also signals the unreaped command directly.
The proofs distinguish a running supervisor from a controller, a collected supervisor, and a process observed through a workspace lease.
A reported PID gives the last three states no signal target.

The source check matches the fork and wait paths, control messages, and signal operations to the model.
It checks the library's explicit Perl calls to `kill`, `waitpid`, and `syscall`, and the calls into the supervisor's private termination functions.
The inherited POSIX signal handler can resend a signal to its own process.
The numeric proof bounds positive targets and their negated process groups using the platform's C integer limit.
[Linux signal targets](https://man7.org/linux/man-pages/man2/kill.2.html)

The model assumes POSIX session creation and process group membership as reported by the kernel.
The supervisor is the sole reaper of its command.
The controller reads the command result from the socket.
Descriptor readiness is advisory, so the supervisor reads its event descriptors without blocking.
An interrupted or stale readiness result with no data returns to exact child observation.
Each readiness wait has a finite bound, so a lost self-pipe wake also returns to direct-child observation.
The source rule requires nonblocking descriptor flags and retries interrupted flag operations.
`EAGAIN` represents unavailable data, while a zero-byte read marks a closed descriptor.
The Lean state model proves that false readiness returns to observation rather than a blocked state.
It also proves that a lost wake returns to observation within the source-bound wait.
Counterexamples remove the nonblocking boundary or the finite wait and must fail their corresponding theorem.
When another thread reaps children of the controller, the wait proof establishes the numeric bounds of the PID.
Tests exercise real sockets and workspace leases.
Substitutes for process calls check external reaping and reject invalid targets without sending signals.

### POSIX session completion

After partitioning inherited endpoints, the session supervisor publishes its readiness record and waits for the custodian's decision.
The custodian owns the only start deadline.
When the deadline expires, the custodian performs one nonblocking readiness check before it rejects the handoff.
An already queued start request remains observable after a scheduling delay.
The readers of the startup frame and the terminal frame follow the same rule at their own deadlines.

After the start request, the custodian accepts only termination or force requests from the driver.
It relays exactly one complete terminal frame and doesn't consume bytes from a later frame.
If the session closes its socket before a stop request arrives, the custodian still reads the queued reply.
A session end-of-file event and a failed start transfer require an exact child reap followed by a typed I/O error result.
The custodian waits for driver release only after the result reaches the driver.
A lost reap or failed result write gives the custodian a nonzero exit, so a clean channel close can't replace a terminal result.

The Lean model proves the queued start and frame observations, typed end-of-file result, publication order, and both nonzero failure exits.
Source-bound counterexamples remove each decision independently and must fail only its corresponding theorem.
Targeted mutation testing exercises the same branches through the public and private protocols.

The Linux path requires an x86-64 or AArch64 LP64 build and a dedicated supervisor that verifies its child subreaper registration before running the command.
The command starts in its own process group within the supervisor's session.
Before signaling the group, the supervisor uses `waitid(P_PID)` with `WNOWAIT` to check its direct child without consuming the exit status.
The unreaped child reserves its PID until the supervisor collects it.
The supervisor can signal the child directly when the kernel reports no exit and the child's group ID differs from its PID.
[Linux child subreapers](https://man7.org/linux/man-pages/man2/PR_SET_CHILD_SUBREAPER.2const.html) · [Linux child wait semantics](https://man7.org/linux/man-pages/man2/waitpid.2.html)

The supervisor reads candidate PIDs from its own thread's `children` file in procfs.
Before signaling a candidate, it requires `waitpid(candidate, WNOHANG)` to return zero.
Procfs may omit a child during concurrent exits.
Successful cleanup requires `waitid(P_ALL)` to report `ECHILD` regardless of the candidate list.
A wait error or cleanup deadline can prevent a successful result.
A presence observation that reports no child or a failure keeps that result when the deadline passes during the observation.
Linux tests observe a private socket held by a child in a separate process group or by a double-forked daemon.
They require the socket to close after task completion and after an interruption returns control.
[Linux procfs child listing](https://man7.org/linux/man-pages/man5/proc_tid_children.5.html)

The checker tests a reversed shard predicate, an extra admission at capacity, and a lower bound that admits process 1.
It also supplies a caller's PID, a collected supervisor's PID, and mismatched session and group identities as candidate signal targets.
Linux counterexamples accept an exit report for another child, signal a candidate after a failed wait, or declare cleanup complete on a wait error other than `ECHILD`.
Each change must fail its corresponding theorem.
The project inspects theorem dependencies using Lean's validation procedure.
[Lean reference](https://lean-lang.org/doc/reference/latest/ValidatingProofs/)

### Nested POSIX deadlines

Each wait of the driver and the pool lasts as long as the wait inside it and a relay margin of `RELAY_SECONDS`.
The driver waits for the readiness frame for the startup deadline of the custodian and the margin.
The timeout frame of the custodian then decides a startup whose session never becomes ready.
The custodian waits `SESSION_STOP_SECONDS` for a stopped session, which covers the cleanup of its descendants and the margin.
After the driver asks a custodian to stop, it waits for that session stop and the margin before it reports a timeout.
The end of the pool and each turn wait up to `FORCE_SECONDS` after the force before they read the terminal frame.

The margin covers what the source can't bound: the preparation of the custodian, the reap of a killed command, and the delivery of a reply over a local socket.
Each theorem takes the margin as a hypothesis, so a machine that exceeds it can still end a startup at the deadline of the driver.

The driver sends `S` as the last step of `start`, and the pool retries only a `process-unstartable` error that `start` raises.
A startup that fails before `S` released no command, so the pool starts it again with new pipes, up to `STARTUP_ATTEMPTS` attempts.
The Lean model proves that the attempts release the command at most once, and that a startup that times out once and then starts releases it exactly once.
It also proves that the deadlines of the attempts of one startup sum to at most 18 seconds.
The fork and a reap after an end of file have no deadline of their own.
The source rules bind each deadline as whole milliseconds, the reply of the custodian at its deadline, the order of the startup, and the bound of the retry.
A deadline that the rules can't read becomes zero, and each theorem requires its inner deadlines and the margin to be positive.
Counterexamples shorten each outer wait, hide the cleanup deadline from the rules, or silence the custodian at its deadline.
Others send `S` before the readiness frame, keep one attempt, or remove the bound of the retry.
Each must fail its corresponding theorem.

## Verdicts of skipped tests

The verdict model shows which tests a run can skip without changing a verdict.
`xt/proofs/VerdictCore.lean` states the model and its theorems for any rules, and it holds the rules of `Verdict.pm`.
`VerdictRules` reads the rules of `Tap.pm`, `Pool.pm`, `Runner.pm`, and `Score.pm` from their source.
`xt/proofs/Verdict.lean` applies each theorem to these rules and evaluates each rule that its proof uses.

`stopAtFirstDecision` shows that stopping at the first decided status gives the state of running every test.
`neutralObservationsDecideNothing` and `neutralInsertion` show that a passing test that never loaded the mutant changes at most the reason of `NoCoverage`.
`skippingATestThatNeverLoads` shows that skipping such a test leaves the status unchanged.
`skippingATestThatNeverReaches` shows that skipping a passing test that loaded the mutant changes at most `Survived` into `NoCoverage`.
Both statuses have the undetected role, so the score stays the same.
`timeoutBudget` shows that the count of timeouts never passes `$TIMEOUTS_TRIED`, and that reaching it ends the work.
`stopOnFailureResult` shows that a test that stops at its first reported failure still gives `fail`.
`scoreIgnoresTheRepresentative` shows that the score after `conclude_inventory` ignores the order of the inventory.
`detectorOutcome` and `detectorKeepsUndetected` show that a detector trial either gives `Killed` or leaves the verdict of the normal order.

The theorems about a skipped test hold under explicit hypotheses.
`NeverLoads` asks for a complete trace and for locality.
The test still loads nothing of the mutant, and it observes what it observed on the original.
`CleanBaseline` asks for a passing baseline run without an anomaly.
`LoadsButNeverReaches` asks for a complete line trace, a mutant that compiles, and a passing run.
`sameObservationsSameVerdict` takes equal observations as its premise `sameCode`.
The run compares compiled code for plain declarations alone, because a setting of a test can give other code another program.
`detectorWithDeterminism` takes a trial that repeats the observation of the normal order as its premise `determinism`.
Lean checks each conclusion from its premises, and the premises remain properties of the tests of each project.

Code inside the debugger callback leaves no line trace, as [the line-trace decision](adr/select-tests-with-a-built-in-line-trace.md) records.
A mutant in that code breaks `LoadsButNeverReaches`, and the model makes no claim about it.
Such a mutant can get `NoCoverage` while a test reaches it, so the run reports less detection than a complete trace gives.
The `file` value of `coverage` needs no line trace and runs every test that loaded the file.
That value depends on `NeverLoads` and `CleanBaseline` alone and avoids the gap of the line trace.

[A table binds the rules of `Verdict.pm` to the code](adr/bind-the-verdict-model-to-its-code-by-a-table.md).
`xt/proofs/VerdictTable.lean` prints what the model does for a finite set of states, observations, and inventories.
The repository holds the printed table as `t/unit/fixtures/verdict-model.txt`, and the checker fails when the two differ.
`t/unit/verdict-model.t` runs `step`, `conclude`, `final`, and `conclude_inventory` on every row.
The test also runs wrong versions of these subroutines, and the table must refuse each of them.
An edit of `Verdict.pm` that keeps every verdict changes neither check.
To change a rule, change the model and then print the table again:

```sh
mise run --quiet proofs -- verdict-model.txt > t/unit/fixtures/verdict-model.txt
```

The table leaves out the `detail` sentences, and `t/unit/verdict.t` checks them.

`VerdictRules` reads the rows of `@KINDS`, the order of the causes in `_supervise`, and the condition of `_observation_record_transition`.
Each rule becomes one line of the generated file.
The model transcribes the rest of these subroutines, and source-bound theorems check by exact text that each transcribed statement stays in place.
The status roles, the selection of covering tests, `confirm`, overlapping runs, and control tests remain outside the model.
The model of a detector trial also leaves out a failed restore, which `_observation_record_transition` reads as `restore_error`.

The checker generates seven single edits of these sources.
`xt/proof-rules.t` checks that each edit changes exactly one line of `VerdictRules`.
Four edits let a plan line revive a failed stream, forget a bail-out, check the deadline before a reported failure, or end on an overflow before a timeout.
The others record every detector trial, invert the release of a detector, or leave the undetected mutants out of the score.
Each edit must fail exactly the theorems that `xt/proofs/check.pl` lists for it.

## Pattern flags

The model reads a pattern as leaves, sets of leaves, sequences, alternatives, greedy and lazy repetition, atomic groups, and lookaround in both directions.
Each leaf takes one step from a position, and the classes of the engine stay abstract.
The flag `m` reaches the start and the end of a line, and the flag `s` reaches any character.
When no leaf of a pattern reads a flag, removing the flag keeps every end of every match from every position, so the first match stays the same.

The Perl source supplies the tables of readers, classes, assertions, and arranging tokens.
It also supplies the guards for an unknown token, a modifier of `m` or `s`, an escaped delimiter, the pattern part of a substitution, and a `qr` object.
The analysis marks a flag unread only when the rule finds it unread, and the mutator skips only a marked flag.
A counterexample for each table and each guard breaks the theorem that depends on it.
`t/assumptions/pattern-flags.t` checks the compiler and the matches of perl for the steps of the model.

## Time budget

`mise run proofs` runs the checker under a limit of 1800 seconds in a container with two processors.
The checker compiles the models and replays their kernels first, then two workers share the counterexamples in private copies of the models and their compiled modules.
At the end it prints the Lean time of each module, summed over the workers, and the wall time of the whole check.

Local runs on two arm64 processors took 332 to 379 seconds, and a run beside other heavy work took 658 seconds.
Hosted x86-64 runners took 477 seconds of wall time for 905 seconds of Lean time on 2026-12-16, and 662 seconds of wall time on 2026-12-21.
The counterexamples of the report and compiler model take 285 of the 905 seconds, and the cache verification model and the two capture models take 272 more.

The local release gate runs the proofs, and no hosted workflow does.
The limit of more than twice the longest run stops a check that never ends.
When a local run passes 900 seconds, the printed times name the module to shrink before a slower machine reaches the limit.

## Coverage records

`Record::parse` folds every interpreter stream of every record file of a task into one record.
The model reads a stream as the records that reach a handler: a hit names a line of a path, and a load serves a path.
`recordIsUnion` proves that the hit lines of the record equal `compactCoverage` of the hit lines of the streams.
`recordIgnoresStreamOrder` proves that every order of the streams gives the same record.
`selectionReadsTheUnion` proves that the record of a test reaches a span of lines exactly when one of its streams hit one of those lines.
`everyRuleKeepsTheUnion` gives, for each rule, streams whose record loses a line of the union without that rule.

The Perl source supplies four rules.
`oneRecordForAllStreams` requires `parse` to declare one record with an empty served map, apply every record of every stream to it, and return it.
`servedKeepsHits` requires `_served` to create the entry of a path only when the record has none.
Both rules also fix the order of the arguments that `parse` and `_served` declare.
`hitAddsItsLine` requires the only `hit` handler to serve its path and set its line.
`onlyHitWritesHits` requires the `seen` and `blind` handlers to only clear the trace of the entry that `_served` returns, and the rest of the module to name neither the served map nor the hits.
Counterexamples start the served map again for each stream, start the entry of a seen path again, drop the line of a hit, and clear the hits on a load.
Two more swap the arguments of `parse` or of `_served`.
Each one fails `recordIsUnion` and the theorem of its rule.

The model takes the streams that `_interpreter_streams` returns as given, and `Coverage::tests_for` stays outside the source rules.
The rules read the source text, so another handler that replaces the whole record without naming the served map or the hits passes them.

## Order of test runs

`Test::Mutation::Scheduler` decides which task starts next, what the end of a test run means, and which job follows.
`xt/proofs/Scheduler.lean` states these decisions as rules and proves what the rules give together.

Two runs of one test can disturb each other, so a failure in an overlap repeats alone before a job records it.
`recordedFailureRanAlone` proves that a recorded failure or timeout comes from a run that no other run of its test overlapped.
`conflictingTestRunsSingly` proves that a test whose repeat passed never overlaps itself again.
`repeatEndsItsJobStep` proves that a repeat asks for no other repeat.

`everyTicketStartsOnce` proves that each start takes one waiting task and keeps the others.
`idleSchedulerStartsATask` proves that a task starts whenever one waits and no test runs.
`turnKeepsEachJob` proves that each choice of the next job takes one job and keeps the others.
`turnEndsWithTheLastJob` proves that a choice finds a job for as long as one remains.
`overlapIsTheLastResort` proves that a job starts beside its own first test only while the first test of every other job is busy too.

A table binds `Scheduler.pm` to the model, as another table binds `Verdict.pm`.
`xt/proofs/SchedulerTable.lean` prints what the model does with at most two running tests, three waiting tasks, and four jobs.
It fails when leaving a rule out of the model changes no row.
The repository holds the printed table as `t/unit/fixtures/scheduler-model.txt`, and the checker fails when the two differ.
`t/unit/scheduler-model.t` runs `take`, `ended`, and `next_job` on every row and compares the whole state after each call.
The test also runs a wrong version of these subroutines for each rule, and the table must refuse each of them.
To change a rule, change the model and then print the table again:

```sh
mise run --quiet proofs -- scheduler-model.txt > t/unit/fixtures/scheduler-model.txt
```

## Job progress

A job of `_execute_jobs` issues each task after its first through one of nine edges.
Four edges repeat tests: an isolated repeat, a control repeat, a read check, and a confirmation.
Two more run the next covering test or start the job again after a discarded detector trial.
The last three compile a source for a syntax check, a code comparison, or a compiler retry.
Each edge spends a repeat that the job holds.
The next covering test grants the three test repeats again, a confirmation grants every covering test again, and a discarded trial starts the job again without its detector.
`stepDecreases` weighs the repeats so that every edge lowers their sum.
`tasksOfEveryJobAreBounded` proves that every finite run of a job with `n` covering tests issues fewer than `1152 * (n + 1)` tasks after its first.
The model starts a job with every repeat open.
A job without tests starts with a compilation, and `firstResultMayAskForTheRetry` proves that its first result can take the retry at once.
A job with tests starts with a test, so the open retry admits more runs than the runner takes.
`noJobIssuesTasksForever` proves that no endless sequence of edges is a run of a job.
`everyRuleIsNeeded` gives, for each edge, a job that can take the edge without end when the edge spends nothing.

`JobProgressRules` binds each edge to the field or memo that spends its repeat in `Runner.pm`.
The rule of an edge reads the check of that field or memo and the statement that spends it.
It reads the definitions that carry the repeat from the task that ends to the task that starts.
It counts the statements that write the field or memo, so a new writer turns the rule off.
One statement of `_repeat_once` spends the control repeat and the read check, and `jobEdgesAreKnown` reads it for both.
The rule of the next covering test reads the statements that end `_record_observation`, so no block keeps the index from its increment.
The rule of the discarded trial also requires a detector before each call of `_discard_detector`.
`resultFollowsItsTask` reads the frame that the edges share.
The payload of a task names the job, the kind, and the test of the call that issued it.
Each step names its arguments in the order of its callers, and `_after_task` gives each result to the step of its kind.
The rule counts each mention of the test in `_next_test`, so the task runs the test that the step chose.
It also reads the statement of `_compile_task` that chooses the switch of an original from the configuration alone.
The job loop gives the syntax check and the code comparison of one original the same key, so a result that crosses the two kinds comes from the same switch.
The key also leaves out the job, and the rule reads the statements that compile an original in the project whatever job asks.
`jobEdgesAreKnown` counts each call that issues a task or enters a step in every subroutine that makes it, so a new call turns the rule off.
The same rule reads `_repeat_once` whole, which issues and marks the control repeat and the read check.
It requires these repeats and the isolated repeat to issue no task when `_next_test` returns none.
The inventory counts calls, so a follow-up that returns a task it already holds passes it.

`subroutinesKeepTheirReviewedText` compares a digest of each subroutine that the rules read with the digest that their review recorded.
A rule reads some statements of a subroutine, and another statement of that subroutine could change what they do.
The digest covers the whole declaration, so a copied job, a rewritten variable, a swapped argument, or another exit of a loop turns the rule off.
It keeps the tokens apart, so two statements that differ only in where a token ends have different digests.
It also reads the lines of a here-document, which the parser keeps outside the token.
The rule also covers `Once::coalesce`, which no other rule reads.
`ProofRules::subroutine` resolves a name as perl does.
It gives a bare declaration the package around it, so a qualified or a lexical declaration counts under the same name.
It refuses a name with two declared bodies, because perl runs the last one, and a name that a glob of the module names.
A declaration without a block declares no body and stays outside the count.
A symbolic reference or another module can still replace a subroutine at run time, and the rules read neither.
Every edit of a reviewed subroutine has a cost.
`xt/proof-rules.t` fails, names the subroutine, and prints its digest.
The person who edits the subroutine reads its rules again and records the digest in `%JOB_REVIEWED` of `xt/lib/ProofRules.pm`.

`_run_order` connects the job loop of `_execute_jobs` with the scheduler.
It keeps each task by its number from its offer to its start, and it reports the end of each run to the scheduler.
`everyTaskReachesThePool` reads these statements and the whole job loop.
The loop gives the pool each task that the scheduler starts, offers each follow-up, and keeps a job until `_publish_finished` publishes its entry.
`idleQueueStartsATask` proves from this rule that a task starts whenever one waits and no test runs.
`isolatedRepeatAsksForNoOther` proves that an isolated repeat ends its step of the job.
Its rule also reads that `_run_order` offers a repeat with its mark.
`_run_order` draws a job from the inventory when the scheduler asks for one.
The scheduler keeps the mutant of each job that waits, and the inventory prepares that job again when its turn comes.
`everyJobIsTakenOnce` proves that each choice takes one job and keeps the others, and that a choice finds a job for as long as one remains.
`inventoryKeepsEachJob` reads how `_run_order` draws and prepares a job.
It also reads the last statement of `_execute_jobs`, which reports the jobs that wait after an interruption as pending.
`poolStopsOnlyWhenIdle` proves that the pool stops only with no running task and no pending checkpoint.
`idlePoolWaitsOnlyForATask` proves that the pool waits only while a task runs.
`flushWaitsWhenNoTaskRuns` reads `_flush` whole.
The flush lets a checkpoint wait exactly when no slot holds a task, and it removes a checkpoint only after that one published.
`decliningCheckpointStaysPending` proves that a checkpoint that declines stays pending with every checkpoint after it.
The same rule reads the turn of `run` from its flush to its call of `_idle_action`, and the statement of `_start` that adds a slot.
A turn holds at least as many tasks at that call as at its flush, because no statement between them takes a task out of its slot.
`checkpointPublishesWhenItMayWait` binds the contract of `Store::checkpoints` that a call with a true argument publishes or raises.
It reads that subroutine whole: both checkpoints decline through a false argument alone, and each other path saves the record or raises.
The same rule requires every other return of `_save_observation` to report success.

Counterexamples drop the marker or the memo of each repeat and keep the detector after a discarded trial.
Others discard a trial without a detector and offer an isolated repeat without its mark.
One forgets the state after the end of a run, so its test stays among the running tests.
Three more forget an offered task, drop a task that the scheduler started, and keep a published job among the unfinished jobs.
Four lose a job or start it twice.
A drawn job starts again in the next turn, and the inventory prepares another mutant than the one whose turn came.
An interrupted run reads the inventory alone and forgets the jobs that wait.
The rest stop the pool with a pending checkpoint or decline an observation without a key.
Eleven more keep the marker of an edge and break another premise of its rule.
They pass no first verdict to the confirmation, retry a compilation that misses no operand, and check the syntax of a mutant after each of its checks.
They compile the mutant under the name of the original, settle the code of the original alone, and leave the compilation of the original without its name.
They read the result of a code comparison as a syntax check, and drop the mark of a control repeat or a read check from its isolated repeat.
The last two change another module: one gives a read operand the kind `0`, and one lets the attribution of a compilation name no cause.
Five more keep the statements that a looser rule would read and change what they do.
A block that never runs holds the increment of the index, another test reaches the task, and the kind chooses the switch of an original.
Each checkpoint of the store returns before it saves.
One more compiles an original in the private directory of a job without tests.
Four more change the pool.
`_flush` gives every checkpoint a false argument or removes a checkpoint that declined.
A turn counts its checkpoints before the flush, and the start of a task forgets the other tasks.
Every counterexample named so far fails each theorem that uses its rule, the theorem of the rule, and the theorem of the reviewed text.
Seven more fail the theorem of the reviewed text alone.
They rewrite the kind that a result carries, record into a copy of the job, and swap two arguments of the save.
They also drop the checkpoints of an interrupted run, drop a waiting task in `Once::coalesce`, and leave the loop of the pool after its first task.
The last one joins a `return` to its value and changes no character besides a space.

The theorems bound the tasks of a job, and a job completes under three assumptions.
The model assumes that every task ends, which the deadlines of the pool give.
It assumes that the pool and `Once::coalesce` give `_scheduled_result` one result for each task that a job issues.
It assumes that the subroutines that `_start` calls leave the slots of the pool alone, so a slot holds a task from its start to its result.
The job loop answers each result with a follow-up or with the end of the job, and `noJobIssuesTasksForever` rules out a follow-up after every result.
The baseline and control runs of `_unmodified` start one task for each test of a fixed list and stay outside the model.
The rules read `Runner.pm`, the checkpoints of the store, and the idle action, the flush, the start, the loop, and the result of the pool.
They also read two values of other modules that a repeat depends on.
`Syntax::PPI` gives each read operand the kind `env` or `file`, and the runner starts the operand with the first letter of that kind.
The recorded imports are then never empty or `0`, so the retry runs once.
`Attribution::compilation` names a cause on every path, so the check of a mutant settles the syntax of its job.
The rules read the source text, so a new statement outside the reviewed subroutines passes them when it names no counted field and issues no task.

## Test the assertions

Run `mise x -- prove -l xt/test-strength.t`.
The test removes assertions, reverses an expected compiler outcome, and narrows the input to an existing test.
It runs the edited Perl tests with independent reference behavior and known defects.
A missed boundary, an incorrect expected result, and a duplicate that identifies itself produce distinct failures.
