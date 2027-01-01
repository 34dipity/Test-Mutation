use v5.36;
use Cwd        ();
use File::Copy ();
use File::Temp ();
use JSON::PP   ();
use POSIX      ();
use lib '.';
use ProofCounterexampleGate;

# The checker forks its counterexample workers, so no buffered output may be copied into them.
STDOUT->autoflush(1);

# The image has no Time::HiRes, and the elapsed clock ticks of POSIX times give each Lean run to a hundredth of a second.
my $TICKS = POSIX::sysconf( POSIX::_SC_CLK_TCK() ) or die 'read the clock tick rate';
sub elapsed_ticks () { return ( POSIX::times() )[0] }
my $run_started = elapsed_ticks();
my %spent;

my $inputs = Cwd::getcwd();
my $work   = File::Temp::tempdir( CLEANUP => 1 );
chdir $work or die "enter $work: $!";
local $ENV{LEAN_PATH} = $work;

sub copied (@names) {
    File::Copy::copy( "$inputs/$_", $_ ) or die "copy $_: $!" for @names;
    return;
}

sub run_lean ($module) {
    my $started = elapsed_ticks();
    open my $process, q{-|}, 'lean', '-DwarningAsError=true', '-o', "$module.olean", "$module.lean"
      or die "start Lean: $!";
    my $output = do { local $/ = undef; readline $process }
      // q{};
    close $process;
    my $status = $?;
    $spent{$module}{runs}++;
    $spent{$module}{ticks} += elapsed_ticks() - $started;
    return ( $status, $output );
}

# One checker for a whole chain held about 2 GiB, the memory limit of the container, so each module replays alone.
sub replayed (@modules) {
    for my $module (@modules) {
        my $started = elapsed_ticks();
        my $status  = system( 'leanchecker', $module );
        $spent{"leanchecker $module"}{runs}++;
        $spent{"leanchecker $module"}{ticks} += elapsed_ticks() - $started;
        next unless $status;
        my $why =
            $status == -1 ? "did not start: $!"
          : $status & 127 ? 'stopped by signal ' . ( $status & 127 )
          :                 'exited with ' . ( $status >> 8 );
        warn "leanchecker $module $why\n";
        return $status;
    }
    return 0;
}

sub checked ($module) {
    my ( $status, $output ) = run_lean($module);
    die "$module failed ($status)\n$output" if $status;
    return $output;
}

sub rules ($variant) {
    File::Copy::copy( "$inputs/$variant.lean", 'Rules.lean' ) or die "copy $variant: $!";
    checked('Rules');
    return;
}

sub capture_rules ($variant) {
    File::Copy::copy( "$inputs/$variant.lean", 'BoundedProcessCaptureRules.lean' )
      or die "copy $variant: $!";
    checked('BoundedProcessCaptureRules');
    return;
}

sub windows_capture_rules ($variant) {
    File::Copy::copy( "$inputs/$variant.lean", 'BoundedWindowsProcessCaptureRules.lean' )
      or die "copy $variant: $!";
    checked('BoundedWindowsProcessCaptureRules');
    return;
}

sub cache_rules ($variant) {
    File::Copy::copy( "$inputs/$variant.lean", 'CacheVerificationRules.lean' )
      or die "copy $variant: $!";
    checked('CacheVerificationRules');
    return;
}

sub report_compiler_rules ($variant) {
    File::Copy::copy( "$inputs/$variant.lean", 'ReportCompilerBoundaryRules.lean' )
      or die "copy $variant: $!";
    checked('ReportCompilerBoundaryRules');
    return;
}

sub memory_rules ($variant) {
    File::Copy::copy( "$inputs/$variant.lean", 'SelfMeasurementMemoryRules.lean' )
      or die "copy $variant: $!";
    checked('SelfMeasurementMemoryRules');
    return;
}

sub deadline_rules ($variant) {
    File::Copy::copy( "$inputs/$variant.lean", 'PosixDeadlineRules.lean' ) or die "copy $variant: $!";
    checked('PosixDeadlineRules');
    return;
}

sub outcome_rules ($variant) {
    File::Copy::copy( "$inputs/$variant.lean", 'OutcomeRules.lean' ) or die "copy $variant: $!";
    checked('OutcomeRules');
    return;
}

sub publication_rules ($variant) {
    File::Copy::copy( "$inputs/$variant.lean", 'PublicationRules.lean' ) or die "copy $variant: $!";
    checked('PublicationRules');
    return;
}

sub verdict_rules ($variant) {
    File::Copy::copy( "$inputs/$variant.lean", 'VerdictRules.lean' ) or die "copy $variant: $!";
    checked('VerdictRules');
    return;
}

sub pattern_flag_rules ($variant) {
    File::Copy::copy( "$inputs/$variant.lean", 'PatternFlagRules.lean' ) or die "copy $variant: $!";
    checked('PatternFlagRules');
    return;
}

sub coverage_record_rules ($variant) {
    File::Copy::copy( "$inputs/$variant.lean", 'CoverageRecordRules.lean' ) or die "copy $variant: $!";
    checked('CoverageRecordRules');
    return;
}

sub job_progress_rules ($variant) {
    File::Copy::copy( "$inputs/$variant.lean", 'JobProgressRules.lean' ) or die "copy $variant: $!";
    checked('JobProgressRules');
    return;
}

my %allowed_axiom = map { $_ => 1 } qw(propext Classical.choice Quot.sound);

sub verify_axioms ( $module, $namespace, @obligations ) {
    my $axioms   = checked($module);
    my %expected = map { $_ => 1 } @obligations;
    for my $line ( split /\n/, $axioms ) {
        my ( $name, $uses ) =
          $line =~ /\A'\Q$namespace\E\.(\w+)' (?:does not depend on any axioms|depends on axioms: \[([^\]]*)\])\z/;
        die "unexpected axiom report: $line" unless defined $name && delete $expected{$name};
        die "unverified axiom in $name: $uses" if defined $uses && grep { !$allowed_axiom{$_} } split /, /, $uses;
        say "Verified $namespace.$name";
    }
    die 'missing proof obligations: ' . join( ', ', sort keys %expected ) if %expected;
    return;
}

sub printed_table ($module) {
    checked($module);
    open my $process, q{-|}, 'lean', '--run', "$module.lean" or die "start Lean: $!";
    my $table = do { local $/ = undef; readline $process };
    close $process or die "$module printed no complete table ($?)\n";
    return $table;
}

sub verify_table ( $module, $name ) {
    my $printed = printed_table($module);
    open my $input, '<:raw', "$inputs/$name" or die "open $name: $!";
    my $held = do { local $/ = undef; readline $input };
    close $input or die "close $name: $!";
    die "$name differs from the table that $module prints\n" if $held ne $printed;
    say "Verified $name";
    return;
}

die "usage: check.pl [verdict-model.txt]\n" if @ARGV && "@ARGV" ne 'verdict-model.txt';
copied(qw(VerdictCore.lean VerdictTable.lean));
checked('VerdictCore');
if (@ARGV) {
    my $table = printed_table('VerdictTable');
    chdir $inputs or die "leave $work: $!";
    print $table  or die "write the table: $!";
    exit;
}
verify_table( 'VerdictTable', 'verdict-model.txt' );
copied(
    qw(Measurement.lean Contracts.lean CacheVerification.lean CacheVerificationContracts.lean ReportCompilerBoundaries.lean ReportCompilerBoundariesContracts.lean SelfMeasurementMemory.lean SelfMeasurementMemoryContracts.lean BoundedProcessCapture.lean BoundedProcessCaptureContracts.lean BoundedWindowsProcessCapture.lean BoundedWindowsProcessCaptureContracts.lean PublicationRules.lean Publication.lean PublicationContracts.lean Verdict.lean VerdictContracts.lean PatternFlagCore.lean PatternFlags.lean PatternFlagsContracts.lean PosixDeadlines.lean PosixDeadlinesContracts.lean CoverageRecord.lean CoverageRecordContracts.lean Outcome.lean OutcomeContracts.lean JobProgress.lean JobProgressContracts.lean)
);
rules('Rules');
checked('Measurement');
verify_axioms( 'Contracts', 'Measurement',
    qw(shardPosition sameVerdicts preparedBound twoConfirmations specificProcessTargets falseReadinessRetriesObservation lostWakeRetriesObservationWithinBound readySessionWaitsForCustodianStart queuedStartRemainsObservableAtDeadline queuedStartupFrameRemainsObservableAtDeadline queuedTerminalFrameRemainsObservableAtDeadline sessionEofPublishesTypedFailure closedStopRelaysQueuedReply sessionFailurePrecedesCustodianExit lostSessionReapCannotExitCleanly failedSessionReplyCannotExitCleanly failedStartPublishesTypedFailure passiveProcessTargets exactCustodianTarget dedicatedSessionIdentity ownedGroupTarget portableGroupCleanupBeforeReap unreapedCommandTarget reservedCommandGroup liveCommandFallback confirmedAdoptedChild exhaustedChildWait compactCoverageMembership coverageMergeCommutative coverageMergeAssociative coverageMergeIdempotent compactedRunCountBound)
);
capture_rules('BoundedProcessCaptureRules');
checked('BoundedProcessCapture');
verify_axioms( 'BoundedProcessCaptureContracts', 'BoundedProcessCapture',
    qw(sharedBudgetConserved retainedBytesWithinBudget discardedReadReportsOverflow overflowStopsRetention stableSignalObservationDeliversOnce clearedSignalObservationRearms observerUsesDetachedSnapshot unconfirmedCaptureHasNoSignalTarget reapedCaptureHasNoSignalTarget observedExitHasNoCleanupTarget stopTargetsOwnedGroup confirmedStartupTargetsOwnedGroup unconfirmedStartupTargetsExactSupervisor startupRegistersBeforeSignals failedStartupReapsSupervisor deadlinesUseMonotonicTime cleanupDrainHasFiniteBound startupHandshakeHasFiniteWait boundedReapUsesNonblockingPolling boundedReapUsesMonotonicTime interruptedReapStillChecksDeadline startupObservationUsesSharedDeadline startupSignalFailureRemainsRetryable startupFailureUsesSharedDeadline capturePhasesShareOperationDeadline finishUsesSharedDeadline activeExitUsesSharedDeadline everyCleanupPathUsesBoundedReap registeredStartupBeginsSupervision workerStatusPreservesLifetimeToken workerStatusStartsGroupStop groupStopPrecedesSupervisorReap descendantCleanupRetainsControlReader workerSignalsRequireSupervisorMediation successfulCleanupSignalIsCounted cleanupCountSurvivesReap cleanupCountSurvivesParse cleanupCountReachesPublicResult verifiedCleanupReportPreservesCount oneVerifiedCleanupSignalRemainsObservable zeroVerifiedCleanupReportMeansNoKillDelivery unverifiedCleanupEncodesUnknown unknownCleanupParsesAsUndef unverifiedCleanupReportsUnknown verifiedCustodyRejectsUnknownRecord unverifiedCustodyRejectsNumericRecord maximumCleanupRecordIsAccepted oversizedCleanupRecordIsRejected cleanupRangeMatchesProductionLimit statusGuardianHoldsUntilRelease releaseObservationFailureKeepsGuardianWaiting successfulTerminalCleanupRequiresDrain failedTerminalCleanupKeepsCustody cleanupFailureKeepsGuardianReaping eventualEchildReleasesGuardian releasedGuardianHasObservedEchild forceGroupStopRequiresUnownedOrReleased activeRemovalRequiresReapedAndReleasedCustody groupOnlyStopMissesDetachedDescendant adoptedDescendantIsDirectChild drainedCustodyHasNoDirectChild ownershipConfirmationStartsWorker treeStopRequestsSupervisor treeStopDrainsDescendants descendantReapIterationsStayBounded descendantEintrRetriesStayBounded descendantProcReadsStayBounded descendantPidValidationStaysBounded descendantSignalIterationsStayBounded descendantDrainPublishesStatus treeStatusPrecedesSupervisorReap)
);
windows_capture_rules('BoundedWindowsProcessCaptureRules');
checked('BoundedWindowsProcessCapture');
verify_axioms( 'BoundedWindowsProcessCaptureContracts', 'BoundedWindowsProcessCapture',
    qw(sharedStreamBudgetConserved retainedBytesWithinSharedBudget outputLimitRequestsJobEnd deadlineRequestsJobEnd deadlineUsesMonotonicTime rootExitRequestsJobEnd jobEndBoundsStreamDrain creationContainsRoot sourceOwnedTranslationUnitIsBound criticalNativeSourceIsBound criticalXsSourceIsBound activeDescendantsRetry zeroActiveCompletesDrain rootExitUsesWholeJobDrain nativeReleaseWaitsAreBounded jobStopAdvancesNativeRelease callbackCompletionAdvancesRelease streamCompletionAdvancesRelease failedCallbackQuiescenceRetainsStorage failedStreamQuiescenceRetainsStorage captureSuccessReleasesNativeOwner captureFailureReleasesNativeOwner captureFailurePreservesPrimaryError incompleteUnregisterRetainsEvent successfulNativeReleaseReportsCompletion explicitReleaseRetainsPointerOnFailure destructorTransfersIncompleteOwner incompleteDeferredRetryRetainsOwner completedDeferredRetryReleasesOwner deferredRetryLimitPlusOneLeavesOne deferredRetryLimitIsPositive lifecycleBoundariesRetryDeferredCleanup deferredCleanupPreservesExclusiveOwnership cleanupWarningPreservesPrimaryException processKeepsPortRetryBoundary acquirePreservesMarkerInvariant releasePreservesMarkerInvariant failedCheckedReleasePreservesLease retryAfterRemovalFailureReleasesLease uncheckedFailureDiscardsGhostOwner reacquireAfterUncheckedFailureRemovesMarker sharedCandidateSurvivesOneRelease lastOwnerRemovesCandidate releasedCandidateCannotAuthorizeReuse identityBoundMarkerRejectsStaleCandidate numberOnlyMarkerAuthorizesStaleCandidate markerReferenceCountIsSourceBound lastOwnerRemovalIsSourceBound checkedReleaseIsSourceBound failedReleaseRetryIsSourceBound destructorFallbackIsSourceBound publicationCleanupIsSourceBound nativeHandleReleaseOrderIsSourceBound nativeOwnerRetentionIsSourceBound launchFailureCleanupIsSourceBound observationReleaseOrderIsSourceBound poolCleanupOrderIsSourceBound completionReleaseIsSourceBound markerIdentityIsSourceBound resolverIdentityIsSourceBound uncheckedFailureDiscardIsSourceBound productionObservationLeaseLifecycle)
);
cache_rules('CacheVerificationRules');
checked('CacheVerification');
verify_axioms( 'CacheVerificationContracts', 'CacheVerification',
    qw(stableInventoryGenerationCoveredWithinRounds interruptionReplaysPending interruptedStateIsUnchanged acceptedSnapshotUsesSameGeneration staleSnapshotCannotBegin staleSnapshotCannotPublish completeAgreementClearsPending nextAcceptedSampleUsesSuccessorSequence partialAgreementRetries malformedAgreementRetries partialMismatchInvalidates malformedPartialMismatchInvalidates lateSameGenerationMismatchInvalidates staleGenerationCompletionIsNoOp rollbackIdentity publicationRequiresAcceptedAgreement staleCompletionRetriesWithoutCache generationCoverageIsSourceBound snapshotReadIsSourceBound snapshotBeginIsSourceBound snapshotRetryIsSourceBound serializedTransactionIsSourceBound replayGenerationIsSourceBound tokenIdentityIsSourceBound agreementGuardIsSourceBound mismatchGuardIsSourceBound atomicRejectionIsSourceBound rollbackIsSourceBound interruptionIsSourceBound observationSetIsSourceBound completeSampleIsSourceBound mismatchDominanceIsSourceBound publicationGateIsSourceBound staleRetryIsSourceBound reusedVerdictEqualsRerun killedReuseNeedsOnlyTestsThroughDetector noCoverageReuseRequiresNoTests reusedVerdictEqualsMeasurement trialsOffReuseEqualsMeasurement partDigestIsInjective reuseShapeIsSourceBound)
);
publication_rules('PublicationRules');
checked('Publication');
verify_axioms( 'PublicationContracts', 'Publication',
    qw(providerCodesAreBound cleanupCodesAreBound restartClearsPermit permitOnlyFromRecordedBegin onePostPerBegin restartAdmitsNoPost restartedAttemptOnlyReconciles ambiguousReplyBlocksRetry rejectedReplyRecovers unstartedRequestRecovers stagedArchiveIsStable retryableStatesPublish publicReleaseIsReadOnly)
);
report_compiler_rules('ReportCompilerBoundaryRules');
checked('ReportCompilerBoundaries');
verify_axioms( 'ReportCompilerBoundariesContracts', 'ReportCompilerBoundaries',
    qw(lockOutcomeExhaustive successfulPublicationIff unavailableLockPreservesGeneration unauthorizedLockCannotPublish logicalBindingMismatchCannotPublish completedPublicationIsOneGeneration postCommitCleanupPreservesCommittedGeneration recoveredPrimaryFailureIsUnchanged unrecoveredRollbackIsIndeterminate failureRolesRemainDistinct lockedReaderObservesOneGeneration intermediateRenameCannotBeObserved identityMismatchCannotObserve forkedCapabilityCannotObserve committedPublicationNeverShowsMixedReports recoveredPublicationNeverShowsMixedReports finishedPublicationShowsStagedReports recoveredPublicationShowsPreviousReports earlierMarkSurvivesRecovery earlierMarkSurvivesPartialCommit reportOnTheMarkStopsPublication compilerInputPermutation compilerBindingSurvivesRetarget compilerProbePermutation privateDependencyDoesNotStopCollection terminalAdviceExhaustive opaquePublicationCapabilityIsSourceBound issuedPublicationCapabilityIsSourceBound livePublicationCapabilityIsSourceBound exclusivePublicationCapabilityIsSourceBound ownedPublicationDirectoryIsSourceBound logicalPublicationBindingIsSourceBound publicationReleaseInvalidationIsSourceBound capabilityIssuerIsSourceBound readerDirectoryIdentityIsSourceBound everyFormatInstallationIsSourceBound lockedCriticalSectionsAreSourceBound primaryFailureClassificationIsSourceBound rollbackFailureClassificationIsSourceBound cleanupFailureClassificationIsSourceBound publicationFailureContextIsSourceBound primaryFailurePrecedenceIsSourceBound mergeSharedLockIsSourceBound mergeFailureReleaseIsSourceBound lockedReaderFailureContextIsSourceBound compilerTargetCanonicalizationIsSourceBound compilerBindingIdentityIsSourceBound pathDependencyCacheOrderIsSourceBound privatePathDependencySkipIsSourceBound productionBoundariesAreSourceBound)
);
memory_rules('SelfMeasurementMemoryRules');
checked('SelfMeasurementMemory');
verify_axioms( 'SelfMeasurementMemoryContracts', 'SelfMeasurementMemory',
    qw(stableCountersContinue changedCountersFailClosed unreadableCountersFailClosed exitedCommandPreservesStatus stopSequenceAlwaysReaps stopSequenceIsBounded perProcessLimitIsSourceBound aggregateLimitIsSourceBound liveCounterPollingIsSourceBound readFailureStopIsSourceBound changedCounterStopIsSourceBound exactChildTargetIsSourceBound boundedEscalationIsSourceBound terminalReapIsSourceBound reportGateIsSourceBound productionMemoryBoundariesAreSourceBound tapReaderIsCutIndependent tapReaderHoldsTheBound tapReaderIsSourceBound tapBlockIsSourceBound poolBuffersAreSourceBound overlongTestOverflowIsSourceBound keptTestBytesFitTheAddressSpace)
);
verdict_rules('VerdictRules');
checked('Verdict');
verify_axioms( 'VerdictContracts', 'Verdict',
    qw(stopAtFirstDecision laterObservationsChangeNothing neutralObservationsDecideNothing neutralInsertion skippingATestThatNeverLoads skippingATestThatNeverReaches timeoutBudget stepNeverDecidesUndetected killedFromStart failedStaysFailed stopOnFailureKeepsTheVerdict stopWinsTheTurn stopOnFailureResult sameObservationsSameVerdict scoreIgnoresTheRepresentative detectorKeepsKilled detectorOutcome detectorKeepsUndetected detectorWithDeterminism detectorTurnsSurvivedIntoKilledOnlyIf neutralChangesTheCoverageReason lineModeSkipChangesTheStatus planThenPassingTestPasses planAfterFailureFails representativeDecidesTheShownStatus timeoutTrialKeepsKilled detectorTurnsTimeoutIntoKilled detectorTurnsNoVerdictIntoKilled timeoutsTriedIsTwo oneTimeoutThenFailKills twoTimeoutsEndTheWork anomalyBeforeBypass bypassBeforeInvalidCall invalidCallBeforeReadCheck readCheckBeforeLimit limitBeforeServed unservedFailDecidesNothing loadFailureBeforeFail conflictWaits servedTimeoutOutranksUnserved conflictAndTimeoutOrder survivedNeedsALoad guardKeepsTheFirstDecision servedAfterLoadKeepsSkipsNeutral survivedNeedsLoadKeepsSkipsNeutral countedTimeoutsEndTheWork waitingBelowTheBudgetKeepsIt positiveBudgetKeepsIt failedRowsKeepTheFailure stopFirstKeepsTheFailure undetectedGroupsKeepTheScore trialNeedsKilledKeepsKilled stepOrderIsSourceBound concludeIsSourceBound timeoutResultIsSourceBound tapFailureIsSourceBound poolEndingIsSourceBound detectorIsSourceBound inventoryIsSourceBound productionVerdictRulesAreSourceBound)
);
checked('PatternFlagCore');
pattern_flag_rules('PatternFlagRules');
checked('PatternFlags');
verify_axioms( 'PatternFlagsContracts', 'PatternFlags',
    qw(knownSpellingsHaveLeaves arrangementsAreModeled unreadLeafKeepsStep unreadFlagKeepsEnds unreadFlagKeepsMatch readersByFlagIsSourceBound spellingsComeFromTheTablesIsSourceBound unreadChecksEveryTokenIsSourceBound escapedDelimiterReadsEveryFlagIsSourceBound lineFlagModifierReadsEveryFlagIsSourceBound regexpObjectsKeepFlagsIsSourceBound flagFactFollowsTheRuleIsSourceBound unreadFlagYieldsNoMutantIsSourceBound productionPatternFlagRulesAreSourceBound)
);
deadline_rules('PosixDeadlineRules');
checked('PosixDeadlines');
verify_axioms( 'PosixDeadlinesContracts', 'PosixDeadlines',
    qw(custodianFrameDecidesStartup sessionStopContainsSessionCleanup expiryContainsSessionStop forcedFrameReachesPool failureBeforeStartReleasedNoCommand retriedStartupReleasesCommandAtMostOnce timedOutStartupIsRetried startupTimeBounded)
);
coverage_record_rules('CoverageRecordRules');
checked('CoverageRecord');
verify_axioms( 'CoverageRecordContracts', 'CoverageRecord',
    qw(recordIsUnion recordIgnoresStreamOrder selectionReadsTheUnion everyRuleKeepsTheUnion oneRecordForAllStreamsIsSourceBound servedKeepsHitsIsSourceBound hitAddsItsLineIsSourceBound onlyHitWritesHitsIsSourceBound)
);
outcome_rules('OutcomeRules');
checked('Outcome');
verify_axioms( 'OutcomeContracts', 'Outcome',
    qw(gateDecides passingRunHasNoEarlierOutcome passedGateMeetsLowerBound failedGateMissesUpperBound undecidedGateStraddlesThreshold mergeKeepsEveryGate requestedFloorTakesPrecedence mergeDecidesAsWhole earlyOutcomesAreSourceBound earlyOutcomeBranchesAreSourceBound unfinishedRunsAreSourceBound boundDenominatorIsSourceBound lowerBoundIsSourceBound upperBoundIsSourceBound failureGateIsSourceBound undecidedGateIsSourceBound mergeFloorIsSourceBound productionOutcomeRulesAreSourceBound)
);
job_progress_rules('JobProgressRules');
checked('JobProgress');
verify_axioms( 'JobProgressContracts', 'JobProgress',
    qw(stepDecreases runsBounded tasksOfEveryJobAreBounded firstResultMayAskForTheRetry noJobIssuesTasksForever fixedPointRunsForever everyRuleIsNeeded idleQueueStartsATask everyJobIsTakenOnce poolStopsOnlyWhenIdle decliningCheckpointStaysPending idlePoolWaitsOnlyForATask isolatedRepeatRunsOnceIsSourceBound controlRepeatRunsOnceIsSourceBound readCheckRunsOnceIsSourceBound syntaxChecksRunOnceIsSourceBound recordAdvancesTheIndexIsSourceBound confirmationRunsOnceIsSourceBound discardDropsTheDetectorIsSourceBound codeComparisonRunsOnceIsSourceBound compilerRetryRunsOnceIsSourceBound isolatedRepeatSkipsTheWaitIsSourceBound retryingCountsIsolatedRepeatsIsSourceBound finishedTestLeavesTheActiveSetIsSourceBound everyTaskReachesThePoolIsSourceBound spreadJobsKeepTheInventoryIsSourceBound poolStopsWhenIdleIsSourceBound flushWaitsWhenNoTaskRunsIsSourceBound checkpointPublishesWhenItMayWaitIsSourceBound jobEdgesAreKnownIsSourceBound resultFollowsItsTaskIsSourceBound subroutinesKeepTheirReviewedTextIsSourceBound)
);
replayed(
    qw(Rules Measurement Contracts BoundedProcessCaptureRules BoundedProcessCapture BoundedProcessCaptureContracts)) ==
  0
  or die "production kernel replay failed: $?";
replayed(qw(BoundedWindowsProcessCaptureRules BoundedWindowsProcessCapture BoundedWindowsProcessCaptureContracts)) == 0
  or die "Windows capture kernel replay failed: $?";
replayed(qw(CacheVerificationRules CacheVerification CacheVerificationContracts)) == 0
  or die "cache verification kernel replay failed: $?";
replayed(qw(PublicationRules Publication PublicationContracts)) == 0
  or die "publication kernel replay failed: $?";
replayed(qw(ReportCompilerBoundaryRules ReportCompilerBoundaries ReportCompilerBoundariesContracts)) == 0
  or die "report and compiler boundary kernel replay failed: $?";
replayed(qw(SelfMeasurementMemoryRules SelfMeasurementMemory SelfMeasurementMemoryContracts)) == 0
  or die "self-measurement memory kernel replay failed: $?";
replayed(qw(VerdictCore VerdictRules Verdict VerdictContracts)) == 0
  or die "verdict kernel replay failed: $?";
replayed(qw(PatternFlagCore PatternFlagRules PatternFlags PatternFlagsContracts)) == 0
  or die "pattern flag kernel replay failed: $?";
replayed(qw(PosixDeadlineRules PosixDeadlines PosixDeadlinesContracts)) == 0
  or die "POSIX deadline kernel replay failed: $?";
replayed(qw(CoverageRecordRules CoverageRecord CoverageRecordContracts)) == 0
  or die "coverage record kernel replay failed: $?";
replayed(qw(Rules Measurement OutcomeRules Outcome OutcomeContracts)) == 0
  or die "outcome kernel replay failed: $?";
replayed(qw(JobProgressRules JobProgress JobProgressContracts)) == 0
  or die "job progress kernel replay failed: $?";

sub declarations ($path) {
    open my $model, '<', $path or die "read $path: $!";
    my ( %declaration, $theorem );
    while ( readline $model ) {
        $theorem = $1 if /\A(?:private )?(?:def|theorem|structure|inductive) (\w+)/;
        $declaration{$.} = $theorem;
    }
    close $model or die "close $path: $!";
    return \%declaration;
}

my @counterexamples;
my %compilations;

# Each counterexample waits in a queue until every model has its own list.
sub rejects_at (@case) {
    push @counterexamples, \@case;
    return;
}

sub rejection ( $variant, $module, $rules, $declaration, $obligations, $allowed = $obligations ) {
    open my $input, '<:raw', "$inputs/$variant.lean" or die "open $variant: $!";
    my $source = do { local $/ = undef; readline $input };
    close $input or die "close $variant: $!";
    die "empty rule input for $variant" unless defined $source && length $source;
    if ( !exists $compilations{$module}{$source} ) {
        $rules->($variant);
        $compilations{$module}{$source} = [ run_lean($module) ];

        # Outcome imports Measurement, so a later model must read the production rules again.
        rules('Rules') if $rules == \&rules;
    }
    my ( $status, $diagnostic ) = $compilations{$module}{$source}->@*;
    my @lines = $diagnostic =~ /^\Q$module\E\.lean:(\d+):\d+: error\b/gm;
    my %found = map { ( $declaration->{$_} || q{} ) => 1 } @lines;
    my $at    = join ', ', sort keys %found;
    return ( "Rejected $variant at $at", undef )
      if ProofCounterexampleGate::valid_rejection( $status, [ keys %found ], $obligations, $allowed );
    return ( "Unexpected $variant at $at", "unexpected result for $variant ($status)\n$diagnostic" );
}

# A worker compiles its share of the counterexamples in a private copy of the models, since each one rewrites a rule module.
sub counterexample_worker ( $worker, $workers ) {
    my $copy = File::Temp::tempdir( CLEANUP => 1 );
    opendir my $entries, $work or die "list $work: $!";
    for my $name ( ProofCounterexampleGate::private_inputs( readdir $entries ) ) {
        File::Copy::copy( "$work/$name", "$copy/$name" ) or die "copy $name: $!";
    }
    closedir $entries or die "close $work: $!";
    chdir $copy       or die "enter $copy: $!";
    local $ENV{LEAN_PATH} = $copy;
    %spent = ();
    my @results = map { [ $_, rejection( $counterexamples[$_]->@* ) ] }
      ProofCounterexampleGate::share( scalar @counterexamples, $workers, $worker )->@*;
    chdir $work or die "leave $copy: $!";
    open my $report, '>', "$work/counterexamples-$worker.json" or die "record worker $worker: $!";
    print {$report} JSON::PP->new->canonical->encode( { results => \@results, spent => \%spent } )
      or die "write worker $worker: $!";
    close $report or die "close worker $worker: $!";
    return;
}

sub check_counterexamples ($workers) {
    my @pids;
    for my $worker ( 0 .. $workers - 1 ) {
        my $pid = fork // die "fork counterexample worker: $!";
        if ( !$pid ) {
            my $done = eval { counterexample_worker( $worker, $workers ); 1 };
            print STDERR $@ if !$done;
            exit( $done ? 0 : 1 );
        }
        push @pids, $pid;
    }
    my @stopped = grep { waitpid( $_, 0 ) != $_ || $? } @pids;
    die "a counterexample worker failed\n" if @stopped;
    my @reports;
    for my $worker ( 0 .. $workers - 1 ) {
        open my $report, '<', "$work/counterexamples-$worker.json" or die "read worker $worker: $!";
        push @reports, JSON::PP->new->decode( do { local $/ = undef; readline $report } );
        close $report or die "close worker $worker: $!";
    }
    my $merged =
      ProofCounterexampleGate::merge( scalar @counterexamples, { results => [], spent => \%spent }, @reports );
    %spent = $merged->{spent}->%*;
    say for $merged->{lines}->@*;
    return $merged->{failures}->@*;
}

my $measurement_declaration = declarations('Measurement.lean');
for my $case (
    [ WrongShard                            => 'sameVerdicts' ],
    [ ExtraJob                              => 'preparedBound' ],
    [ ReservedPid                           => 'specificProcessTargets' ],
    [ BlockingReadinessRead                 => 'falseReadinessRetriesObservation' ],
    [ UnboundedLostWakeObservation          => 'lostWakeRetriesObservationWithinBound' ],
    [ PrecedingUnboundedLostWakeObservation => 'lostWakeRetriesObservationWithinBound' ],
    [ SessionStartDeadline                  => 'readySessionWaitsForCustodianStart' ],
    [ DroppedExpiredStartQueueCheck         => 'queuedStartRemainsObservableAtDeadline' ],
    [ DroppedExpiredStartupFrameCheck       => 'queuedStartupFrameRemainsObservableAtDeadline' ],
    [ DroppedExpiredTerminalFrameCheck      => 'queuedTerminalFrameRemainsObservableAtDeadline' ],
    [ DroppedSessionEofReply                => 'sessionEofPublishesTypedFailure' ],
    [ LostReplyAfterClosedStop              => 'closedStopRelaysQueuedReply' ],
    [ DroppedSessionFailureRelease          => 'sessionFailurePrecedesCustodianExit' ],
    [ CleanExitAfterLostSessionReap         => 'lostSessionReapCannotExitCleanly' ],
    [ CleanExitAfterFailedSessionReply      => 'failedSessionReplyCannotExitCleanly' ],
    [ DroppedStartFailureReply              => 'failedStartPublishesTypedFailure' ],
    [ ForeignSession                        => 'dedicatedSessionIdentity' ],
    [ ForeignGroup                          => 'ownedGroupTarget' ],
    [ DroppedPortableGroupCleanup           => 'portableGroupCleanupBeforeReap' ],
    [ DifferentChild                        => 'reservedCommandGroup' ],
    [ FailedChildWait                       => 'confirmedAdoptedChild' ],
    [ FailedDrain                           => 'exhaustedChildWait' ],
  )
{
    my ( $variant, $obligation ) = @$case;
    rejects_at( $variant, 'Measurement', \&rules, $measurement_declaration, [$obligation] );
}

my $capture_declaration             = declarations('BoundedProcessCapture.lean');
my @derived_cleanup_report_failures = qw(
  verifiedCleanupReportPreservesCount
  oneVerifiedCleanupSignalRemainsObservable
  zeroVerifiedCleanupReportMeansNoKillDelivery
);
my %capture_allowed_failures = (
    UncountedDescendantCleanupSignal     => [ 'successfulCleanupSignalIsCounted', @derived_cleanup_report_failures ],
    DroppedDescendantCleanupSignalReport => [ 'cleanupCountReachesPublicResult',  @derived_cleanup_report_failures ],
    ResetCleanupCountAfterReap           => [ 'cleanupCountSurvivesReap',         @derived_cleanup_report_failures ],
    ResetCleanupCountAfterParse          => [ 'cleanupCountSurvivesParse',        @derived_cleanup_report_failures ],
    ResetCleanupCountBeforeResult        => [ 'cleanupCountReachesPublicResult',  @derived_cleanup_report_failures ],
    DroppedDescendantCleanupAccumulator  => [ 'cleanupCountSurvivesReap',         @derived_cleanup_report_failures ],
    StatusBeforeDescendantDrain          =>
      [ @derived_cleanup_report_failures, qw(releasedGuardianHasObservedEchild descendantDrainPublishesStatus) ],
    CleanupFailureExitsGuardian =>
      [qw(successfulTerminalCleanupRequiresDrain failedTerminalCleanupKeepsCustody cleanupFailureKeepsGuardianReaping)],
    BlockingGuardianReleaseRetry          => [qw(releaseObservationFailureKeepsGuardianWaiting)],
    PrecedingBlockingGuardianReleaseRetry => [qw(releaseObservationFailureKeepsGuardianWaiting)],
    GuardianReleaseFailureEscapesRetry    => [qw(releaseObservationFailureKeepsGuardianWaiting)],
    UnclosedGuardianStatusBeforeRelease   => [
        qw(releaseObservationFailureKeepsGuardianWaiting successfulTerminalCleanupRequiresDrain failedTerminalCleanupKeepsCustody cleanupFailureKeepsGuardianReaping)
    ],
    BlockingTerminalGuardianRetry     => [qw(failedTerminalCleanupKeepsCustody cleanupFailureKeepsGuardianReaping)],
    TerminalExitBeforeDescendantDrain =>
      [qw(successfulTerminalCleanupRequiresDrain failedTerminalCleanupKeepsCustody cleanupFailureKeepsGuardianReaping)],
    SingleAttemptTerminalGuardian =>
      [qw(successfulTerminalCleanupRequiresDrain failedTerminalCleanupKeepsCustody cleanupFailureKeepsGuardianReaping)],
    TerminalCleanupBreaksBeforeDrain =>
      [qw(successfulTerminalCleanupRequiresDrain failedTerminalCleanupKeepsCustody cleanupFailureKeepsGuardianReaping)],
    TerminalDrainFailureEscapesRetry =>
      [qw(successfulTerminalCleanupRequiresDrain failedTerminalCleanupKeepsCustody cleanupFailureKeepsGuardianReaping)],
    SkippedTerminalDescendantCleanup =>
      [qw(successfulTerminalCleanupRequiresDrain failedTerminalCleanupKeepsCustody cleanupFailureKeepsGuardianReaping)],
);

for my $case (
    [ AliasedCaptureObserverSnapshot => 'observerUsesDetachedSnapshot' ],
    [
        UnboundedDescendantReapIteration => 'descendantReapIterationsStayBounded',
        'descendantEintrRetriesStayBounded', 'treeStopDrainsDescendants'
    ],
    [ UnboundedDescendantEintrRetry      => 'descendantEintrRetriesStayBounded',     'treeStopDrainsDescendants' ],
    [ UnboundedDescendantProcRead        => 'descendantProcReadsStayBounded',        'treeStopDrainsDescendants' ],
    [ UnboundedDescendantPidValidation   => 'descendantPidValidationStaysBounded',   'treeStopDrainsDescendants' ],
    [ UnboundedDescendantSignalIteration => 'descendantSignalIterationsStayBounded', 'treeStopDrainsDescendants' ],
    [ OverRetainedCaptureRead            => 'readConservesSharedBudget',             'overflowStopsRetention' ],
    [ GrowingCaptureBudget               => 'readConservesSharedBudget',             'overflowStopsRetention' ],
    [ MissedCaptureOverflow              => 'discardedReadReportsOverflow',          'overflowStopsRetention' ],
    [ RepeatedCaptureSignal              => 'stableSignalObservationDeliversOnce' ],
    [ UnrearmedCaptureSignal             => 'clearedSignalObservationRearms' ],
    [ MisplacedCaptureSignalRearm        => 'clearedSignalObservationRearms' ],
    [ PositiveCaptureGroup               => 'stopTargetsOwnedGroup', 'confirmedStartupTargetsOwnedGroup' ],
    [ UnconfirmedCaptureGroup            => 'unconfirmedCaptureHasNoSignalTarget' ],
    [ ReapedCaptureGroup                 => 'reapedCaptureHasNoSignalTarget' ],
    [ ObservedExitAsActiveCapture        => 'observedExitHasNoCleanupTarget' ],
    [ LateCaptureRegistration            => 'startupRegistersBeforeSignals', 'registeredStartupBeginsSupervision' ],
    [ StartupConfirmedChild              => 'confirmedStartupTargetsOwnedGroup' ],
    [ StartupUnconfirmedGroup            => 'unconfirmedStartupTargetsExactSupervisor' ],
    [
        UnreapedStartupFailure => 'failedStartupReapsSupervisor',
        'startupFailureUsesSharedDeadline',
        'everyCleanupPathUsesBoundedReap'
    ],
    [ PrematureSupervisorObservation => 'workerStatusStartsGroupStop' ],
    [
        MissingWorkerStatusStop => 'workerStatusStartsGroupStop',
        'groupStopPrecedesSupervisorReap', 'treeStatusPrecedesSupervisorReap'
    ],
    [ MissingWorkerStatusChannel => 'workerStatusPreservesLifetimeToken' ],
    [ PrematureSupervisorReap    => 'groupStopPrecedesSupervisorReap',    'treeStatusPrecedesSupervisorReap' ],
    [ UnwaitedWorkerStatus       => 'workerStatusPreservesLifetimeToken', 'treeStopDrainsDescendants' ],
    [
        ReleasedSupervisorToken => 'workerStatusPreservesLifetimeToken',
        'statusGuardianHoldsUntilRelease'
    ],
    [
        ReleaseFlagInitiallyTrue => 'workerStatusPreservesLifetimeToken',
        'statusGuardianHoldsUntilRelease'
    ],
    [
        WallClockCaptureDeadline => 'deadlinesUseMonotonicTime',
        'boundedReapUsesMonotonicTime',
        'everyCleanupPathUsesBoundedReap'
    ],
    [ UnboundedCaptureCleanup         => 'cleanupDrainHasFiniteBound' ],
    [ UnboundedOwnershipHandshake     => 'startupHandshakeHasFiniteWait' ],
    [ BlockingCaptureReap             => 'boundedReapUsesNonblockingPolling', 'everyCleanupPathUsesBoundedReap' ],
    [ IndependentStartupReapDeadline  => 'startupFailureUsesSharedDeadline',  'everyCleanupPathUsesBoundedReap' ],
    [ IndependentFinishReapDeadline   => 'finishUsesSharedDeadline',          'everyCleanupPathUsesBoundedReap' ],
    [ IndependentActiveReapDeadline   => 'activeExitUsesSharedDeadline',      'everyCleanupPathUsesBoundedReap' ],
    [ RegeneratedCapturePhaseDeadline => 'capturePhasesShareOperationDeadline' ],
    [ ClosedControlAfterWorkerWait    => 'descendantCleanupRetainsControlReader' ],
    [ ParentDirectWorkerSignal        => 'workerSignalsRequireSupervisorMediation' ],
    [ LatchedFailedStartupStop        => 'startupSignalFailureRemainsRetryable' ],
    [ EarlyEintrReapRetry             => 'interruptedReapStillChecksDeadline', 'everyCleanupPathUsesBoundedReap' ],
    [ UnboundedStartupObservation     => 'startupObservationUsesSharedDeadline' ],
    [ ReleasedWorkerBeforeOwnership   => 'ownershipConfirmationStartsWorker' ],
    [ MissingCaptureSubreaper         => 'treeStopRequestsSupervisor' ],
    [ BypassedDescendantCleanup       => 'treeStopDrainsDescendants' ],
    [
        UncountedDescendantCleanupSignal => 'successfulCleanupSignalIsCounted',
        'zeroVerifiedCleanupReportMeansNoKillDelivery'
    ],
    [
        DroppedDescendantCleanupSignalReport => 'cleanupCountReachesPublicResult',
        'zeroVerifiedCleanupReportMeansNoKillDelivery'
    ],
    [
        StatusBeforeDescendantDrain => 'zeroVerifiedCleanupReportMeansNoKillDelivery',
        'releasedGuardianHasObservedEchild', 'descendantDrainPublishesStatus'
    ],
    [ GroupTargetedDescendantCleanup => 'treeStopDrainsDescendants' ],
    [ ResetCleanupCountAfterReap     => 'cleanupCountSurvivesReap',  'zeroVerifiedCleanupReportMeansNoKillDelivery' ],
    [ ResetCleanupCountAfterParse    => 'cleanupCountSurvivesParse', 'zeroVerifiedCleanupReportMeansNoKillDelivery' ],
    [
        ResetCleanupCountBeforeResult => 'cleanupCountReachesPublicResult',
        'zeroVerifiedCleanupReportMeansNoKillDelivery'
    ],
    [
        EncodedUnverifiedCleanupAsZero => 'unverifiedCleanupEncodesUnknown',
        'unverifiedCleanupReportsUnknown'
    ],
    [
        ParsedUnknownCleanupAsZero => 'unknownCleanupParsesAsUndef',
        'unverifiedCleanupReportsUnknown'
    ],
    [ AcceptedUnknownWithVerifiedCustody    => 'verifiedCustodyRejectsUnknownRecord' ],
    [ AcceptedNumericWithoutVerifiedCustody => 'unverifiedCustodyRejectsNumericRecord' ],
    [ AcceptedOversizedCleanupRecord        => 'oversizedCleanupRecordIsRejected' ],
    [
        DroppedDescendantCleanupAccumulator => 'cleanupCountSurvivesReap',
        'zeroVerifiedCleanupReportMeansNoKillDelivery'
    ],
    [ SingleAttemptDescendantCleanup => 'cleanupFailureKeepsGuardianReaping' ],
    [
        CleanupFailureExitsGuardian => 'cleanupFailureKeepsGuardianReaping',
        'failedTerminalCleanupKeepsCustody'
    ],
    [ BlockingGuardianReleaseRetry          => 'releaseObservationFailureKeepsGuardianWaiting' ],
    [ PrecedingBlockingGuardianReleaseRetry => 'releaseObservationFailureKeepsGuardianWaiting' ],
    [ GuardianReleaseFailureEscapesRetry    => 'releaseObservationFailureKeepsGuardianWaiting' ],
    [
        UnclosedGuardianStatusBeforeRelease => 'releaseObservationFailureKeepsGuardianWaiting',
        'successfulTerminalCleanupRequiresDrain', 'failedTerminalCleanupKeepsCustody',
        'cleanupFailureKeepsGuardianReaping'
    ],
    [
        BlockingTerminalGuardianRetry => 'failedTerminalCleanupKeepsCustody',
        'cleanupFailureKeepsGuardianReaping'
    ],
    [
        TerminalExitBeforeDescendantDrain => 'successfulTerminalCleanupRequiresDrain',
        'failedTerminalCleanupKeepsCustody'
    ],
    [
        SingleAttemptTerminalGuardian => 'successfulTerminalCleanupRequiresDrain',
        'failedTerminalCleanupKeepsCustody', 'cleanupFailureKeepsGuardianReaping'
    ],
    [
        TerminalCleanupBreaksBeforeDrain => 'successfulTerminalCleanupRequiresDrain',
        'failedTerminalCleanupKeepsCustody', 'cleanupFailureKeepsGuardianReaping'
    ],
    [
        TerminalDrainFailureEscapesRetry => 'successfulTerminalCleanupRequiresDrain',
        'failedTerminalCleanupKeepsCustody', 'cleanupFailureKeepsGuardianReaping'
    ],
    [
        SkippedTerminalDescendantCleanup => 'successfulTerminalCleanupRequiresDrain',
        'failedTerminalCleanupKeepsCustody', 'cleanupFailureKeepsGuardianReaping'
    ],
    [ PrematureGroupStopBeforeRelease => 'forceGroupStopRequiresUnownedOrReleased' ],
    [ PrematureActiveRemoval          => 'activeRemovalRequiresReapedAndReleasedCustody' ],
    [
        IncompleteDescendantDrain => 'treeStopDrainsDescendants',
        'releasedGuardianHasObservedEchild'
    ],
    [ BlockingDescendantDrain     => 'treeStopDrainsDescendants' ],
    [ WallClockDescendantDrain    => 'treeStopDrainsDescendants' ],
    [ UnconfirmedCaptureSubreaper => 'treeStopRequestsSupervisor' ],
  )
{
    my ( $variant, @obligations ) = @$case;
    my $allowed = $capture_allowed_failures{$variant} || \@obligations;
    rejects_at( $variant, 'BoundedProcessCapture', \&capture_rules, $capture_declaration, \@obligations, $allowed );
}

my $windows_capture_declaration = declarations('BoundedWindowsProcessCapture.lean');
for my $case (
    [ OverRetainedWindowsRead       => 'readConservesSharedBudget' ],
    [ GrowingWindowsBudget          => 'readConservesSharedBudget' ],
    [ WallClockWindowsDeadline      => 'deadlineUsesMonotonicTime' ],
    [ MissedWindowsOverflowEnd      => 'outputLimitRequestsJobEnd' ],
    [ MissedWindowsDeadlineEnd      => 'deadlineRequestsJobEnd' ],
    [ MissedWindowsRootExitEnd      => 'rootExitRequestsJobEnd', 'rootExitUsesWholeJobDrain' ],
    [ UnboundedWindowsStreamCleanup => 'jobEndBoundsStreamDrain' ],
    [
        RootOnlyWindowsJobStop => 'zeroActiveCompletesDrain',
        'rootExitUsesWholeJobDrain', 'criticalNativeSourceIsBound'
    ],
    [
        MissingExtendedStartupInfo => 'creationContainsRoot',
        'rootExitUsesWholeJobDrain', 'criticalNativeSourceIsBound'
    ],
    [ EarlyReturnBeforeWindowsRemainingDeadline  => 'criticalNativeSourceIsBound' ],
    [ EarlyReturnBeforeWindowsJobStop            => 'criticalNativeSourceIsBound' ],
    [ EarlyReturnBeforeWindowsCallbackUnregister => 'criticalNativeSourceIsBound' ],
    [ EarlyReturnBeforeWindowsStreamQuiesce      => 'criticalNativeSourceIsBound' ],
    [ EarlyReturnBeforeWindowsNativeRelease      => 'criticalNativeSourceIsBound' ],
    [ EarlyReturnBeforeWindowsProcessSpawn       => 'criticalNativeSourceIsBound' ],
    [ ChangedWindowsNativeReturnType             => 'criticalNativeSourceIsBound' ],
    [ ChangedWindowsNativeStorageClass           => 'criticalNativeSourceIsBound' ],
    [ PrefixedWindowsNativeDeclaration           => 'criticalNativeSourceIsBound' ],
    [ AliasedWindowsNewPort                      => 'sourceOwnedTranslationUnitIsBound' ],
    [
        PodHiddenWindowsProcessModule => 'criticalXsSourceIsBound',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [ EarlyWindowsCleanupWarningExit => 'sourceOwnedTranslationUnitIsBound' ],
    [ AdditionalWindowsXsInclude     => 'sourceOwnedTranslationUnitIsBound' ],
    [
        CommandGeneratedWindowsXsInclude => 'criticalXsSourceIsBound',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        RelocatedWindowsXsDirectives => 'criticalXsSourceIsBound',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [ EmbeddedWindowsXsTypemap => 'sourceOwnedTranslationUnitIsBound' ],
    [
        InitExitBeforeNewPortDeferredRetry => 'criticalXsSourceIsBound',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        InitExitBeforeLaunchDeferredRetry => 'criticalXsSourceIsBound',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        InitExitBeforePortDeferredRetry => 'criticalXsSourceIsBound',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        EarlyXsExitBeforeWindowsEndJob => 'criticalXsSourceIsBound',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        EarlyXsExitBeforeWindowsRelease => 'criticalXsSourceIsBound',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        EarlyXsExitBeforeWindowsDestructor => 'criticalXsSourceIsBound',
        'destructorTransfersIncompleteOwner',         'completedDeferredRetryReleasesOwner',
        'deferredCleanupPreservesExclusiveOwnership', 'processKeepsPortRetryBoundary',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        ShortCircuitedWindowsJobAttribute => 'criticalNativeSourceIsBound',
        'creationContainsRoot', 'rootExitUsesWholeJobDrain'
    ],
    [
        DecoyExtendedWindowsStartupFlag => 'criticalNativeSourceIsBound',
        'creationContainsRoot', 'rootExitUsesWholeJobDrain'
    ],
    [
        RetrylessWindowsJobStop => 'activeDescendantsRetry',
        'rootExitUsesWholeJobDrain', 'criticalNativeSourceIsBound'
    ],
    [
        MissingWindowsCompletionEvent => 'nativeReleaseWaitsAreBounded',
        'callbackCompletionAdvancesRelease', 'criticalNativeSourceIsBound'
    ],
    [
        UnboundedWindowsCallbackWait => 'nativeReleaseWaitsAreBounded',
        'callbackCompletionAdvancesRelease', 'criticalNativeSourceIsBound'
    ],
    [
        BlockingWindowsOverlappedObservation => 'nativeReleaseWaitsAreBounded',
        'streamCompletionAdvancesRelease', 'criticalNativeSourceIsBound'
    ],
    [
        UnboundedWindowsEventWait => 'nativeReleaseWaitsAreBounded',
        'streamCompletionAdvancesRelease', 'criticalNativeSourceIsBound'
    ],
    [
        PerStreamWindowsReleaseDeadline => 'nativeReleaseWaitsAreBounded',
        'jobStopAdvancesNativeRelease', 'criticalNativeSourceIsBound'
    ],
    [
        FreedFailedWindowsUnregister => 'failedCallbackQuiescenceRetainsStorage',
        'failedStreamQuiescenceRetainsStorage', 'criticalNativeSourceIsBound'
    ],
    [
        FreedFailedWindowsStreamQuiesce => 'failedCallbackQuiescenceRetainsStorage',
        'failedStreamQuiescenceRetainsStorage', 'criticalNativeSourceIsBound'
    ],
    [ MissingWindowsCaptureSuccessRelease => 'captureSuccessReleasesNativeOwner' ],
    [ MissingWindowsCaptureFailureRelease => 'captureFailureReleasesNativeOwner' ],
    [
        ReplacedWindowsCapturePrimaryFailure => 'captureFailurePreservesPrimaryError',
        'captureFailureReleasesNativeOwner', 'cleanupWarningPreservesPrimaryException'
    ],
    [
        ClosedPendingWindowsUnregisterEvent => 'incompleteUnregisterRetainsEvent',
        'criticalNativeSourceIsBound'
    ],
    [
        ClosedEarlyWindowsUnregisterEvent => 'incompleteUnregisterRetainsEvent',
        'criticalNativeSourceIsBound'
    ],
    [
        IgnoredWindowsStopReleaseFailure => 'failedCallbackQuiescenceRetainsStorage',
        'failedStreamQuiescenceRetainsStorage', 'criticalNativeSourceIsBound'
    ],
    [
        IgnoredWindowsUnregisterReleaseFailure => 'failedCallbackQuiescenceRetainsStorage',
        'failedStreamQuiescenceRetainsStorage', 'criticalNativeSourceIsBound'
    ],
    [
        IgnoredWindowsStreamReleaseFailure => 'failedCallbackQuiescenceRetainsStorage',
        'failedStreamQuiescenceRetainsStorage', 'criticalNativeSourceIsBound'
    ],
    [
        UnreportedWindowsNativeRelease => 'successfulNativeReleaseReportsCompletion',
        'captureSuccessReleasesNativeOwner',      'captureFailureReleasesNativeOwner',
        'explicitReleaseRetainsPointerOnFailure', 'destructorTransfersIncompleteOwner',
        'completedDeferredRetryReleasesOwner',
        'deferredCleanupPreservesExclusiveOwnership', 'criticalNativeSourceIsBound'
    ],
    [
        ClearedWindowsPointerBeforeRelease => 'explicitReleaseRetainsPointerOnFailure',
        'captureSuccessReleasesNativeOwner', 'captureFailureReleasesNativeOwner',
        'criticalXsSourceIsBound',           'sourceOwnedTranslationUnitIsBound'
    ],
    [
        UnconditionallyClearedWindowsPointer => 'explicitReleaseRetainsPointerOnFailure',
        'captureSuccessReleasesNativeOwner', 'captureFailureReleasesNativeOwner',
        'criticalXsSourceIsBound',           'sourceOwnedTranslationUnitIsBound'
    ],
    [
        DroppedDeferredWindowsOwner => 'destructorTransfersIncompleteOwner',
        'completedDeferredRetryReleasesOwner', 'deferredCleanupPreservesExclusiveOwnership',
        'processKeepsPortRetryBoundary',       'criticalXsSourceIsBound',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [ DroppedDeferredWindowsRetry          => 'incompleteDeferredRetryRetainsOwner' ],
    [ DroppedDeferredWindowsRetryHead      => 'incompleteDeferredRetryRetainsOwner' ],
    [ MergedDeferredWindowsRetryElse       => 'incompleteDeferredRetryRetainsOwner' ],
    [ UncountedDeferredWindowsBatch        => 'deferredRetryLimitPlusOneLeavesOne' ],
    [ SplitDeferredWindowsBatchIncrement   => 'deferredRetryLimitPlusOneLeavesOne' ],
    [ UnreachableDeferredWindowsBatchCount => 'deferredRetryLimitPlusOneLeavesOne' ],
    [
        UnreachableDeferredWindowsDetachLoop => 'deferredRetryLimitPlusOneLeavesOne',
        'incompleteDeferredRetryRetainsOwner'
    ],
    [ UnreachableDeferredWindowsDetachLock        => 'deferredRetryLimitPlusOneLeavesOne' ],
    [ EarlyReleasedDeferredWindowsDetachLock      => 'deferredRetryLimitPlusOneLeavesOne' ],
    [ EarlyReturnBeforeDeferredWindowsDetachLock  => 'deferredRetryLimitPlusOneLeavesOne' ],
    [ NestedReturnBeforeDeferredWindowsDetachLock => 'deferredRetryLimitPlusOneLeavesOne' ],
    [
        GotoBeforeDeferredWindowsDetachLock => 'deferredRetryLimitPlusOneLeavesOne',
        'incompleteDeferredRetryRetainsOwner'
    ],
    [ InfiniteLoopBeforeDeferredWindowsDetachLock => 'deferredRetryLimitPlusOneLeavesOne' ],
    [ EarlyReturnAfterDeferredWindowsDetachLock   => 'incompleteDeferredRetryRetainsOwner' ],
    [ DecoyDeferredWindowsDetachUnlock            => 'incompleteDeferredRetryRetainsOwner' ],
    [ ForgedDeferredWindowsOwnerSkeleton          => 'incompleteDeferredRetryRetainsOwner' ],
    [ DroppedDetachedWindowsBatch                 => 'incompleteDeferredRetryRetainsOwner' ],
    [
        PreprocessorGuardedDeferredWindowsDetachLoop => 'incompleteDeferredRetryRetainsOwner',
        'deferredRetryLimitPlusOneLeavesOne', 'deferredCleanupPreservesExclusiveOwnership',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        MacroRedefinedDeferredWindowsLock => 'incompleteDeferredRetryRetainsOwner',
        'deferredRetryLimitPlusOneLeavesOne', 'deferredCleanupPreservesExclusiveOwnership',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        GloballyRedefinedDeferredWindowsLock => 'incompleteDeferredRetryRetainsOwner',
        'deferredRetryLimitPlusOneLeavesOne', 'deferredCleanupPreservesExclusiveOwnership',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        UnexpectedDeferredWindowsMacro => 'incompleteDeferredRetryRetainsOwner',
        'deferredRetryLimitPlusOneLeavesOne', 'deferredCleanupPreservesExclusiveOwnership',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        DuplicateDeferredWindowsMacro => 'incompleteDeferredRetryRetainsOwner',
        'deferredRetryLimitPlusOneLeavesOne', 'deferredCleanupPreservesExclusiveOwnership',
        'deferredRetryLimitIsPositive',       'sourceOwnedTranslationUnitIsBound'
    ],
    [
        ZeroDeferredWindowsBatchLimit => 'deferredRetryLimitIsPositive',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        DigraphDeferredWindowsBatchLimit => 'deferredRetryLimitIsPositive',
        'incompleteDeferredRetryRetainsOwner',        'deferredRetryLimitPlusOneLeavesOne',
        'deferredCleanupPreservesExclusiveOwnership', 'sourceOwnedTranslationUnitIsBound'
    ],
    [
        CWhitespaceDeferredWindowsBatchLimit => 'deferredRetryLimitIsPositive',
        'incompleteDeferredRetryRetainsOwner',        'deferredRetryLimitPlusOneLeavesOne',
        'deferredCleanupPreservesExclusiveOwnership', 'sourceOwnedTranslationUnitIsBound'
    ],
    [
        ParenthesizedZeroDeferredWindowsBatchLimit => 'deferredRetryLimitIsPositive',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        SuffixedZeroDeferredWindowsBatchLimit => 'deferredRetryLimitIsPositive',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        CommentPrefixedDeferredWindowsOwnerGuard => 'incompleteDeferredRetryRetainsOwner',
        'deferredRetryLimitPlusOneLeavesOne', 'deferredCleanupPreservesExclusiveOwnership',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        DigraphExtendedDeferredWindowsOwnerScope => 'deferredCleanupPreservesExclusiveOwnership',
        'incompleteDeferredRetryRetainsOwner'
    ],
    [ XsOverridesDeferredWindowsBatchLimit => 'sourceOwnedTranslationUnitIsBound' ],
    [ XsRedefinesDeferredWindowsLock       => 'sourceOwnedTranslationUnitIsBound' ],
    [ XsRedefinesDeferredWindowsRetry      => 'sourceOwnedTranslationUnitIsBound' ],
    [
        MissingDeferredWindowsRetryBoundary => 'lifecycleBoundariesRetryDeferredCleanup',
        'processKeepsPortRetryBoundary', 'criticalXsSourceIsBound',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        DuplicateDeferredWindowsOwner => 'deferredCleanupPreservesExclusiveOwnership',
        'incompleteDeferredRetryRetainsOwner'
    ],
    [
        ResetDeferredWindowsOwner => 'deferredCleanupPreservesExclusiveOwnership',
        'incompleteDeferredRetryRetainsOwner'
    ],
    [ DroppedDeferredWindowsQueueHead              => 'incompleteDeferredRetryRetainsOwner' ],
    [ UnreachableDeferredWindowsRetrySplice        => 'incompleteDeferredRetryRetainsOwner' ],
    [ EarlyReturnBeforeDeferredWindowsRetrySplice  => 'incompleteDeferredRetryRetainsOwner' ],
    [ NestedReturnBeforeDeferredWindowsRetrySplice => 'incompleteDeferredRetryRetainsOwner' ],
    [ ProcessExitBeforeDeferredWindowsRetrySplice  => 'incompleteDeferredRetryRetainsOwner' ],
    [ ClobberedDeferredWindowsRetryHead            => 'incompleteDeferredRetryRetainsOwner' ],
    [ MisplacedDeferredWindowsRetrySplice          => 'incompleteDeferredRetryRetainsOwner' ],
    [ UnreachableDeferredWindowsRetryAppend        => 'incompleteDeferredRetryRetainsOwner' ],
    [
        ClobberedWindowsCleanupWarningException => 'cleanupWarningPreservesPrimaryException',
        'captureFailureReleasesNativeOwner', 'captureFailurePreservesPrimaryError',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        InterruptedWindowsCaptureFailure => 'captureFailurePreservesPrimaryError',
        'captureFailureReleasesNativeOwner', 'cleanupWarningPreservesPrimaryException'
    ],
    [
        MissingNewPortDeferredRetry => 'lifecycleBoundariesRetryDeferredCleanup',
        'criticalXsSourceIsBound', 'sourceOwnedTranslationUnitIsBound'
    ],
    [
        MissingLaunchDeferredRetry => 'lifecycleBoundariesRetryDeferredCleanup',
        'criticalXsSourceIsBound', 'sourceOwnedTranslationUnitIsBound'
    ],
    [
        MissingPortDestroyDeferredRetry => 'lifecycleBoundariesRetryDeferredCleanup',
        'processKeepsPortRetryBoundary', 'criticalXsSourceIsBound',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        UnreachableNewPortDeferredRetry => 'lifecycleBoundariesRetryDeferredCleanup',
        'criticalXsSourceIsBound', 'sourceOwnedTranslationUnitIsBound'
    ],
    [
        UnreachableLaunchDeferredRetry => 'lifecycleBoundariesRetryDeferredCleanup',
        'criticalXsSourceIsBound', 'sourceOwnedTranslationUnitIsBound'
    ],
    [
        UnreachablePortDestroyDeferredRetry => 'lifecycleBoundariesRetryDeferredCleanup',
        'processKeepsPortRetryBoundary', 'criticalXsSourceIsBound',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        DroppedWindowsProcessPortOwner => 'processKeepsPortRetryBoundary',
        'sourceOwnedTranslationUnitIsBound'
    ],
    [
        BreakawayWindowsJob => 'creationContainsRoot',
        'rootExitUsesWholeJobDrain', 'criticalNativeSourceIsBound'
    ],
    [ UncountedObservationMarker => 'markerReferenceCountIsSourceBound', 'productionObservationLeaseLifecycle' ],
    [
        LeakedObservationMarker => 'lastOwnerRemovalIsSourceBound',
        'failedReleaseRetryIsSourceBound', 'productionObservationLeaseLifecycle'
    ],
    [ UncheckedObservationRelease   => 'checkedReleaseIsSourceBound',     'productionObservationLeaseLifecycle' ],
    [ FailedMarkerRemovalDropsLease => 'failedReleaseRetryIsSourceBound', 'productionObservationLeaseLifecycle' ],
    [
        UncheckedFailureLeavesGhostOwner => 'uncheckedFailureDiscardIsSourceBound',
        'productionObservationLeaseLifecycle'
    ],
    [ MissingMarkerDestructorFallback => 'destructorFallbackIsSourceBound', 'productionObservationLeaseLifecycle' ],
    [ FailedPublicationLeavesMarker   => 'publicationCleanupIsSourceBound', 'productionObservationLeaseLifecycle' ],
    [
        DroppedHandleLeaseBeforeRelease => 'nativeHandleReleaseOrderIsSourceBound',
        'productionObservationLeaseLifecycle'
    ],
    [ DroppedObservationLease       => 'nativeOwnerRetentionIsSourceBound', 'productionObservationLeaseLifecycle' ],
    [ LeakedFailedLaunchObservation => 'launchFailureCleanupIsSourceBound', 'productionObservationLeaseLifecycle' ],
    [
        DroppedObservationOwnerBeforeRelease => 'observationReleaseOrderIsSourceBound',
        'productionObservationLeaseLifecycle'
    ],
    [
        ObservationStateChangedBeforeRelease => 'poolCleanupOrderIsSourceBound',
        'productionObservationLeaseLifecycle'
    ],
    [
        MissingObservationRelease => 'poolCleanupOrderIsSourceBound',
        'completionReleaseIsSourceBound', 'productionObservationLeaseLifecycle'
    ],
    [ UnboundMarkerIdentity     => 'markerIdentityIsSourceBound',   'productionObservationLeaseLifecycle' ],
    [ UnvalidatedMarkerIdentity => 'resolverIdentityIsSourceBound', 'productionObservationLeaseLifecycle' ],
  )
{
    my ( $variant, @obligations ) = @$case;
    rejects_at( $variant, 'BoundedWindowsProcessCapture',
        \&windows_capture_rules, $windows_capture_declaration, \@obligations );
}

my $cache_declaration = declarations('CacheVerification.lean');
for my $case (
    [ UnboundedRotationSequence         => 'stableInventoryGenerationCoveredWithinRounds' ],
    [ GenerationWithoutOriginals        => 'generationCoverageIsSourceBound' ],
    [ SplitVerificationSnapshot         => 'snapshotReadIsSourceBound' ],
    [ CrossGenerationVerificationBegin  => 'snapshotBeginIsSourceBound' ],
    [ DeferredVerificationTransaction   => 'serializedTransactionIsSourceBound' ],
    [ ReplayAcrossGeneration            => 'replayGenerationIsSourceBound' ],
    [ TokenWithoutGeneration            => 'tokenIdentityIsSourceBound' ],
    [ AgreementWithoutToken             => 'agreementGuardIsSourceBound' ],
    [ MismatchAcrossGeneration          => 'mismatchGuardIsSourceBound' ],
    [ SplitMismatchInvalidation         => 'atomicRejectionIsSourceBound' ],
    [ FailedRollbackRetainsWrites       => 'rollbackIsSourceBound' ],
    [ InterruptedCompletion             => 'interruptionIsSourceBound' ],
    [ DuplicateObservationAccepted      => 'observationSetIsSourceBound' ],
    [ PartialAgreement                  => 'completeSampleIsSourceBound', 'observationSetIsSourceBound' ],
    [ DelayedPartialMismatch            => 'mismatchDominanceIsSourceBound' ],
    [ IgnoredStaleSnapshotStart         => 'snapshotRetryIsSourceBound' ],
    [ IgnoredAgreementCompletion        => 'publicationGateIsSourceBound', 'staleRetryIsSourceBound' ],
    [ StaleCompletionKeepsCache         => 'staleRetryIsSourceBound',      'snapshotRetryIsSourceBound' ],
    [ CoveredNoCoverageStored           => 'reusedVerdictEqualsRerun',     'noCoverageReuseRequiresNoTests' ],
    [ ReuseWithoutKeyComparison         => 'reusedVerdictEqualsRerun',     'reusedVerdictEqualsMeasurement' ],
    [ UnobservedCompileReadsReused      => 'reusedVerdictEqualsRerun',     'reusedVerdictEqualsMeasurement' ],
    [ UncheckedCompileReads             => 'reusedVerdictEqualsRerun',     'reusedVerdictEqualsMeasurement' ],
    [ KeyWithoutTestFacts               => 'reusedVerdictEqualsRerun' ],
    [ TestFactWithoutRunInputs          => 'reusedVerdictEqualsRerun', 'reusedVerdictEqualsMeasurement' ],
    [ KilledKeyThroughEveryTest         => 'killedReuseNeedsOnlyTestsThroughDetector' ],
    [ DetectorHintsUnderCache           => 'reusedVerdictEqualsRerun' ],
    [ UnframedDigestParts               => 'partDigestIsInjective' ],
    [ UnmarkedDetectorKey               => 'reuseShapeIsSourceBound' ],
    [ TrialEntryUnmarked                => 'reusedVerdictEqualsMeasurement' ],
    [ TrialReusedWithoutTrials          => 'reusedVerdictEqualsMeasurement' ],
    [ TrialReusedWithIneligibleDetector => 'reusedVerdictEqualsMeasurement' ],
    [ TrialKeyWithoutDetectorFacts      => 'reusedVerdictEqualsMeasurement' ],
  )
{
    my ( $variant, @obligations ) = @$case;
    rejects_at( $variant, 'CacheVerification', \&cache_rules, $cache_declaration, \@obligations );
}
my $report_compiler_declaration = declarations('ReportCompilerBoundaries.lean');
for my $case (
    [ ForgeablePublicationLock   => 'opaquePublicationCapabilityIsSourceBound' ],
    [ RegisteredPublicationState => 'opaquePublicationCapabilityIsSourceBound' ],
    [ StrongPublicationOwner     => 'opaquePublicationCapabilityIsSourceBound' ],
    [ ClonedPublicationLock      => 'opaquePublicationCapabilityIsSourceBound' ],
    [ UncheckedPublicationOwner  => 'issuedPublicationCapabilityIsSourceBound' ],
    [ UncheckedPublicationSeal   => 'issuedPublicationCapabilityIsSourceBound' ],
    [
        UncheckedPublicationCapability => 'issuedPublicationCapabilityIsSourceBound',
        'livePublicationCapabilityIsSourceBound', 'exclusivePublicationCapabilityIsSourceBound',
        'ownedPublicationDirectoryIsSourceBound', 'publicationReleaseInvalidationIsSourceBound'
    ],
    [
        UncheckedReaderDirectoryIdentity => 'readerDirectoryIdentityIsSourceBound',
        'committedPublicationNeverShowsMixedReports', 'recoveredPublicationNeverShowsMixedReports',
        'earlierMarkSurvivesRecovery',                'earlierMarkSurvivesPartialCommit'
    ],
    [ MergeReadAfterIdentityChecks       => 'readerDirectoryIdentityIsSourceBound' ],
    [ UncheckedLogicalPublicationBinding => 'logicalPublicationBindingIsSourceBound' ],
    [ PartialReportInstallation          => 'everyFormatInstallationIsSourceBound' ],
    [ ForkedPublicationCapability        => 'capabilityIssuerIsSourceBound' ],
    [ ForkingLockedCriticalSection       => 'lockedCriticalSectionsAreSourceBound' ],
    [
        LostPrimaryPublicationFailure => 'primaryFailureClassificationIsSourceBound',
        'rollbackFailureClassificationIsSourceBound'
    ],
    [ LostRollbackPublicationFailure => 'rollbackFailureClassificationIsSourceBound' ],
    [ MisclassifiedCleanupFailure    => 'cleanupFailureClassificationIsSourceBound' ],
    [ LostPublicationFailureContext  => 'publicationFailureContextIsSourceBound' ],
    [ LostLockedReaderFailureContext => 'lockedReaderFailureContextIsSourceBound' ],
    [ UnlockedMergeReportRead        => 'mergeSharedLockIsSourceBound' ],
    [ MergeReadBeforeDirectoryLock   => 'mergeSharedLockIsSourceBound' ],
    [ UnreleasedFailedMergeRead      => 'mergeFailureReleaseIsSourceBound' ],
    [
        UnmarkedPublication => 'committedPublicationNeverShowsMixedReports',
        'recoveredPublicationNeverShowsMixedReports', 'finishedPublicationShowsStagedReports',
        'recoveredPublicationShowsPreviousReports',   'earlierMarkSurvivesRecovery',
        'earlierMarkSurvivesPartialCommit'
    ],
    [
        RollbackUnmarksBeforeRestore => 'recoveredPublicationNeverShowsMixedReports',
        'recoveredPublicationShowsPreviousReports'
    ],
    [
        CommitUnmarksBeforeInstall => 'committedPublicationNeverShowsMixedReports',
        'finishedPublicationShowsStagedReports', 'earlierMarkSurvivesPartialCommit'
    ],
    [
        IgnoredIncompletePublication => 'committedPublicationNeverShowsMixedReports',
        'recoveredPublicationNeverShowsMixedReports', 'earlierMarkSurvivesRecovery',
        'earlierMarkSurvivesPartialCommit'
    ],
    [
        ListedIncompletePublication => 'committedPublicationNeverShowsMixedReports',
        'recoveredPublicationNeverShowsMixedReports', 'earlierMarkSurvivesRecovery',
        'earlierMarkSurvivesPartialCommit'
    ],
    [ UnconditionalCommitUnmark => 'committedPublicationNeverShowsMixedReports', 'earlierMarkSurvivesPartialCommit' ],
    [
        EarlierMarkClearedBesideLeftReport => 'committedPublicationNeverShowsMixedReports',
        'earlierMarkSurvivesPartialCommit'
    ],
    [ ReportReplacesTheMark        => 'committedPublicationNeverShowsMixedReports', 'reportOnTheMarkStopsPublication' ],
    [ UncanonicalCompilerTarget    => 'compilerTargetCanonicalizationIsSourceBound' ],
    [ PhysicalCompilerBinding      => 'compilerBindingIdentityIsSourceBound' ],
    [ PrematurePathDependencyCache => 'pathDependencyCacheOrderIsSourceBound' ],
    [ PrivatePathDependencyStopsCollection => 'privatePathDependencySkipIsSourceBound' ],
  )
{
    my ( $variant, @obligations ) = @$case;
    rejects_at( $variant, 'ReportCompilerBoundaries', \&report_compiler_rules,
        $report_compiler_declaration, \@obligations, [ @obligations, 'productionBoundariesAreSourceBound' ] );
}
my $memory_declaration = declarations('SelfMeasurementMemory.lean');
for my $case (
    [ UnboundedMeasurementProcess       => 'perProcessLimitIsSourceBound', 'keptTestBytesFitTheAddressSpace' ],
    [ UnboundedMeasurementContainer     => 'aggregateLimitIsSourceBound' ],
    [ OvercommittedMeasurementContainer => 'aggregateLimitIsSourceBound' ],
    [ DeferredMemoryObservation         => 'liveCounterPollingIsSourceBound' ],
    [ MemoryReadFailureDoesNotStopChild => 'readFailureStopIsSourceBound' ],
    [ MemoryChangeDoesNotStopChild      => 'changedCounterStopIsSourceBound' ],
    [ GroupMemorySignal                 => 'exactChildTargetIsSourceBound' ],
    [ BlockingMemoryStop                => 'boundedEscalationIsSourceBound' ],
    [ MemoryStopDoesNotReap             => 'terminalReapIsSourceBound' ],
    [ ReportWithoutMemoryCheck          => 'reportGateIsSourceBound' ],
    [ ReportOutsideMemoryCheck          => 'reportGateIsSourceBound' ],
    [ UncheckedCompleteLine             => 'tapReaderIsSourceBound' ],
    [ ReadPastOverlongLine              => 'tapReaderIsSourceBound' ],
    [ UnboundedUnfinishedLine           => 'tapReaderIsSourceBound' ],
    [ ReadAfterOverlongStream           => 'tapReaderIsSourceBound' ],
    [ UnboundedYamlBlock                => 'tapBlockIsSourceBound' ],
    [ UncountedBlockLine                => 'tapBlockIsSourceBound' ],
    [ UncountedBlockOpening             => 'tapBlockIsSourceBound' ],
    [ LargeHeldLine                     => 'keptTestBytesFitTheAddressSpace' ],
    [ GrowingStreamTail                 => 'poolBuffersAreSourceBound' ],
    [ UnboundedDigestTail               => 'poolBuffersAreSourceBound' ],
    [ OverlongTestKeepsGoing            => 'overlongTestOverflowIsSourceBound' ],
  )
{
    my ( $variant, @obligations ) = @$case;
    rejects_at( $variant, 'SelfMeasurementMemory', \&memory_rules,
        $memory_declaration, \@obligations, [ @obligations, 'productionMemoryBoundariesAreSourceBound' ] );
}
my $deadline_declaration = declarations('PosixDeadlines.lean');
for my $case (
    [ DriverWaitsInnerStartup          => 'custodianFrameDecidesStartup' ],
    [ CustodianSilentAtStartupDeadline => 'custodianFrameDecidesStartup' ],
    [ SessionStopInsideCleanup         => 'sessionStopContainsSessionCleanup' ],
    [ ExpiryInsideSessionStop          => 'expiryContainsSessionStop' ],
    [ UnparsedDescendantCleanup        => 'sessionStopContainsSessionCleanup', 'forcedFrameReachesPool' ],
    [ CollectRightAfterForce           => 'forcedFrameReachesPool' ],
    [ SupervisedCollectRightAfterForce => 'forcedFrameReachesPool' ],
    [
        StartSentBeforeReady => 'failureBeforeStartReleasedNoCommand',
        'retriedStartupReleasesCommandAtMostOnce', 'timedOutStartupIsRetried'
    ],
    [ SingleStartupAttempt  => 'timedOutStartupIsRetried' ],
    [ UnboundedStartupRetry => 'startupTimeBounded' ],
  )
{
    my ( $variant, @obligations ) = @$case;
    rejects_at( $variant, 'PosixDeadlines', \&deadline_rules, $deadline_declaration, \@obligations );
}
my $outcome_declaration = declarations('Outcome.lean');
for my $case (
    [ EarlyOutcomeAfterVerdicts => 'earlyOutcomesAreSourceBound',        'passingRunHasNoEarlierOutcome' ],
    [ InterruptionMeasured      => 'earlyOutcomeBranchesAreSourceBound', 'passingRunHasNoEarlierOutcome' ],
    [ UnfinishedRunMeasured     => 'unfinishedRunsAreSourceBound',       'passingRunHasNoEarlierOutcome' ],
    [
        TimeoutCountedUndetected => 'boundDenominatorIsSourceBound',
        'passedGateMeetsLowerBound', 'failedGateMissesUpperBound', 'undecidedGateStraddlesThreshold'
    ],
    [
        TimeoutsOutsideTheBounds => 'boundDenominatorIsSourceBound',
        'passedGateMeetsLowerBound', 'failedGateMissesUpperBound', 'undecidedGateStraddlesThreshold'
    ],
    [
        LowerBoundCountsTimeoutsDetected => 'lowerBoundIsSourceBound',
        'passedGateMeetsLowerBound', 'undecidedGateStraddlesThreshold'
    ],
    [
        UpperBoundOmitsTimeouts => 'upperBoundIsSourceBound',
        'failedGateMissesUpperBound', 'undecidedGateStraddlesThreshold'
    ],
    [
        FailureReadsMeasuredScore => 'failureGateIsSourceBound',
        'undecidedGateIsSourceBound', 'failedGateMissesUpperBound', 'passedGateMeetsLowerBound',
        'undecidedGateStraddlesThreshold'
    ],
    [
        UndecidedGatePasses => 'undecidedGateIsSourceBound',
        'passedGateMeetsLowerBound', 'undecidedGateStraddlesThreshold'
    ],
    [ MergeDropsDisagreeingFloors => 'mergeFloorIsSourceBound', 'mergeKeepsEveryGate' ],
    [ MergeKeepsFirstFloor        => 'mergeFloorIsSourceBound', 'mergeKeepsEveryGate' ],
  )
{
    my ( $variant, @obligations ) = @$case;
    rejects_at( $variant, 'Outcome', \&outcome_rules, $outcome_declaration, \@obligations,
        [ @obligations, 'productionOutcomeRulesAreSourceBound' ] );
}
my $publication_declaration = declarations('Publication.lean');
for my $case (
    [ AbandonedSubmissionClaim      => 'retryableStatesPublish' ],
    [ AmbiguousReplyCleanup         => 'cleanupCodesAreBound', 'ambiguousReplyBlocksRetry' ],
    [ LostRetryState                => 'retryableStatesPublish' ],
    [ ResubmittedAttempt            => 'permitOnlyFromRecordedBegin', 'restartedAttemptOnlyReconciles' ],
    [ ResubmittedPublicRelease      => 'permitOnlyFromRecordedBegin', 'publicReleaseIsReadOnly' ],
    [ RetryWithoutProviderOutcome   => 'restartedAttemptOnlyReconciles' ],
    [ UnrecordedSubmissionAttempt   => 'permitOnlyFromRecordedBegin' ],
    [ UnstartedRequestLeftAmbiguous => 'unstartedRequestRecovers' ],
  )
{
    my ( $variant, @obligations ) = @$case;
    rejects_at( $variant, 'Publication', \&publication_rules, $publication_declaration, \@obligations );
}
my $verdict_declaration = declarations('Verdict.lean');
for my $case (
    [
        OneTimeoutTried => qw(conflictAndTimeoutOrder oneTimeoutThenFailKills servedTimeoutOutranksUnserved
          timeoutTrialKeepsKilled timeoutsTriedIsTwo)
    ],
    [
        NoTimeoutTried => qw(conflictAndTimeoutOrder oneTimeoutThenFailKills servedTimeoutOutranksUnserved timeoutBudget
          timeoutTrialKeepsKilled timeoutsTriedIsTwo)
    ],
    [ ThirdTimeoutWaits => qw(detectorTurnsTimeoutIntoKilled timeoutBudget twoTimeoutsEndTheWork) ],
    [
        UnguardedDecidedState => qw(detectorKeepsUndetected detectorTurnsNoVerdictIntoKilled
          detectorTurnsSurvivedIntoKilledOnlyIf detectorTurnsTimeoutIntoKilled detectorWithDeterminism
          laterObservationsChangeNothing neutralInsertion neutralObservationsDecideNothing skippingATestThatNeverLoads
          skippingATestThatNeverReaches stepNeverDecidesUndetected stopAtFirstDecision timeoutBudget twoTimeoutsEndTheWork)
    ],
    [
        SurvivedWithoutLoad => qw(neutralChangesTheCoverageReason neutralInsertion neutralObservationsDecideNothing
          skippingATestThatNeverLoads skippingATestThatNeverReaches survivedNeedsALoad)
    ],
    [
        ServedBeforeLoadCheck => qw(neutralChangesTheCoverageReason neutralInsertion neutralObservationsDecideNothing
          skippingATestThatNeverLoads survivedNeedsALoad)
    ],
    [ UnservedTimeoutIgnored => qw(limitBeforeServed) ],
    [ LoadFailureAfterFail   => qw(loadFailureBeforeFail) ],
    [
        SwappedConflictWait =>
          qw(anomalyBeforeBypass conflictAndTimeoutOrder conflictWaits detectorTurnsNoVerdictIntoKilled)
    ],
    [ LaterTimeoutReplacesWaiting => qw(servedTimeoutOutranksUnserved) ],
    [
        UncountedTimeout => qw(detectorTurnsTimeoutIntoKilled limitBeforeServed timeoutBudget twoTimeoutsEndTheWork)
    ],
    [
        PlanRevivesFailedStream => qw(failedStaysFailed planAfterFailureFails stopOnFailureKeepsTheVerdict
          stopOnFailureResult)
    ],
    [ DeadlineBeforeStop        => qw(stopOnFailureResult stopWinsTheTurn) ],
    [ DetectedDuplicatesGrouped => qw(scoreIgnoresTheRepresentative) ],
    [
        RecordedDetectorTrial => qw(detectorKeepsKilled detectorKeepsUndetected detectorOutcome
          detectorTurnsSurvivedIntoKilledOnlyIf detectorWithDeterminism timeoutTrialKeepsKilled)
    ],
    [ InvalidCallBeforeBypass    => qw(stepOrderIsSourceBound) ],
    [ ReadCheckBeforeInvalidCall => qw(stepOrderIsSourceBound) ],
    [ LimitBeforeReadCheck       => qw(stepOrderIsSourceBound) ],
    [ SwappedCoverageReasons     => qw(concludeIsSourceBound) ],
    [ SwappedLimitReasons        => qw(timeoutResultIsSourceBound) ],
    [ BailOutForgotten           => qw(tapFailureIsSourceBound) ],
    [ OverflowBeforeTimeout      => qw(poolEndingIsSourceBound) ],
    [ InvertedDetectorRelease    => qw(detectorIsSourceBound) ],
    [ DuplicateKeptBesideIgnored => qw(inventoryIsSourceBound) ],
  )
{
    my ( $variant, @obligations ) = ( $case->@*, 'productionVerdictRulesAreSourceBound' );
    rejects_at( $variant, 'Verdict', \&verdict_rules, $verdict_declaration, \@obligations );
}
my $pattern_flag_declaration = declarations('PatternFlags.lean');
for my $case (
    [ DollarReadsNoFlag       => 'unreadLeafKeepsStep' ],
    [ DotReadsNoFlag          => 'unreadLeafKeepsStep' ],
    [ UnmodeledClass          => 'knownSpellingsHaveLeaves' ],
    [ UnmodeledAssertion      => 'knownSpellingsHaveLeaves' ],
    [ UnmodeledArrangement    => 'arrangementsAreModeled' ],
    [ UnmodeledGroup          => 'arrangementsAreModeled' ],
    [ UnmodeledOperator       => 'arrangementsAreModeled' ],
    [ UnmodeledControl        => 'arrangementsAreModeled' ],
    [ SwappedReaders          => 'readersByFlagIsSourceBound' ],
    [ UnknownTokenSkipped     => 'unreadChecksEveryTokenIsSourceBound' ],
    [ EscapedDelimiterUnread  => 'unreadChecksEveryTokenIsSourceBound' ],
    [ WholeTokenRead          => 'unreadChecksEveryTokenIsSourceBound' ],
    [ EscapedDelimiterIgnored => 'escapedDelimiterReadsEveryFlagIsSourceBound' ],
    [ AnyAssertionKnown       => 'spellingsComeFromTheTablesIsSourceBound' ],
    [ LineFlagModifierKept    => 'lineFlagModifierReadsEveryFlagIsSourceBound' ],
    [ RegexpObjectFlagsRead   => 'regexpObjectsKeepFlagsIsSourceBound' ],
    [ EveryFlagUnread         => 'flagFactFollowsTheRuleIsSourceBound' ],
    [ EveryFlagSkipped        => 'unreadFlagYieldsNoMutantIsSourceBound' ],
  )
{
    my ( $variant, @obligations ) = @$case;
    rejects_at( $variant, 'PatternFlags', \&pattern_flag_rules,
        $pattern_flag_declaration, \@obligations, [ @obligations, 'productionPatternFlagRulesAreSourceBound' ] );
}
my $coverage_record_declaration = declarations('CoverageRecord.lean');
for my $case (
    [ ResetRecordPerStream => 'recordIsUnion', 'oneRecordForAllStreamsIsSourceBound' ],
    [ ResetSeenPathHits    => 'recordIsUnion', 'servedKeepsHitsIsSourceBound' ],
    [ DropHit              => 'recordIsUnion', 'hitAddsItsLineIsSourceBound' ],
    [ ResetHitsOnLoad      => 'recordIsUnion', 'onlyHitWritesHitsIsSourceBound' ],
    [ SwapParseArguments   => 'recordIsUnion', 'oneRecordForAllStreamsIsSourceBound' ],
    [ SwapServedArguments  => 'recordIsUnion', 'servedKeepsHitsIsSourceBound' ],
  )
{
    my ( $variant, @obligations ) = @$case;
    rejects_at( $variant, 'CoverageRecord', \&coverage_record_rules, $coverage_record_declaration, \@obligations );
}
my $job_progress_declaration = declarations('JobProgress.lean');
for my $case (
    [ IsolatedRepeatUnmarked     => 'tasksOfEveryJobAreBounded', 'isolatedRepeatRunsOnceIsSourceBound' ],
    [ ControlRepeatsAlways       => 'tasksOfEveryJobAreBounded', 'controlRepeatRunsOnceIsSourceBound' ],
    [ ReadCheckUnmarked          => 'tasksOfEveryJobAreBounded', 'readCheckRunsOnceIsSourceBound' ],
    [ RequestedRepeatUnmarked    => 'tasksOfEveryJobAreBounded', 'jobEdgesAreKnownIsSourceBound' ],
    [ SyntaxNeverSettles         => 'tasksOfEveryJobAreBounded', 'syntaxChecksRunOnceIsSourceBound' ],
    [ IndexStaysPut              => 'tasksOfEveryJobAreBounded', 'recordAdvancesTheIndexIsSourceBound' ],
    [ ConfirmationUnmarked       => 'tasksOfEveryJobAreBounded', 'confirmationRunsOnceIsSourceBound' ],
    [ DiscardKeepsDetector       => 'tasksOfEveryJobAreBounded', 'discardDropsTheDetectorIsSourceBound' ],
    [ CodeNeverSettles           => 'tasksOfEveryJobAreBounded', 'codeComparisonRunsOnceIsSourceBound' ],
    [ RetryWithImports           => 'tasksOfEveryJobAreBounded', 'compilerRetryRunsOnceIsSourceBound' ],
    [ IsolatedRepeatWaits        => 'idleQueueStartsATask',      'isolatedRepeatSkipsTheWaitIsSourceBound' ],
    [ IsolatedRepeatUncounted    => 'idleQueueStartsATask',      'retryingCountsIsolatedRepeatsIsSourceBound' ],
    [ StopWithPendingCheckpoints => 'poolStopsOnlyWhenIdle',     'poolStopsWhenIdleIsSourceBound' ],
    [
        CheckpointDeclinesWhenItMayWait => 'poolStopsOnlyWhenIdle',
        'idlePoolWaitsOnlyForATask', 'checkpointPublishesWhenItMayWaitIsSourceBound'
    ],
    [ UncheckedRequestedRepeat => 'tasksOfEveryJobAreBounded', 'jobEdgesAreKnownIsSourceBound' ],
    [ DiscardWithoutDetector   => 'tasksOfEveryJobAreBounded', 'discardDropsTheDetectorIsSourceBound' ],
    [
        ObservationDeclinesWithoutKey => 'poolStopsOnlyWhenIdle',
        'idlePoolWaitsOnlyForATask', 'checkpointPublishesWhenItMayWaitIsSourceBound'
    ],
    [ ConfirmationForgetsFirst         => 'tasksOfEveryJobAreBounded', 'confirmationRunsOnceIsSourceBound' ],
    [ RetryWithoutMissingOperands      => 'tasksOfEveryJobAreBounded', 'compilerRetryRunsOnceIsSourceBound' ],
    [ SyntaxCheckRepeatsTheMutant      => 'tasksOfEveryJobAreBounded', 'syntaxChecksRunOnceIsSourceBound' ],
    [ CodeMutantNamedOriginal          => 'tasksOfEveryJobAreBounded', 'codeComparisonRunsOnceIsSourceBound' ],
    [ CodeSettlesTheOriginalAlone      => 'tasksOfEveryJobAreBounded', 'codeComparisonRunsOnceIsSourceBound' ],
    [ OriginalCompileUnnamed           => 'tasksOfEveryJobAreBounded', 'resultFollowsItsTaskIsSourceBound' ],
    [ CodeResultReadAsSyntax           => 'tasksOfEveryJobAreBounded', 'resultFollowsItsTaskIsSourceBound' ],
    [ ControlForgottenByIsolation      => 'tasksOfEveryJobAreBounded', 'controlRepeatRunsOnceIsSourceBound' ],
    [ ReadCheckForgottenByIsolation    => 'tasksOfEveryJobAreBounded', 'readCheckRunsOnceIsSourceBound' ],
    [ ReadOperandKindZero              => 'tasksOfEveryJobAreBounded', 'compilerRetryRunsOnceIsSourceBound' ],
    [ CompilationWithoutCause          => 'tasksOfEveryJobAreBounded', 'syntaxChecksRunOnceIsSourceBound' ],
    [ FinishedTestStaysActive          => 'idleQueueStartsATask',      'finishedTestLeavesTheActiveSetIsSourceBound' ],
    [ FinishedTestKeepsItsEntry        => 'idleQueueStartsATask',      'finishedTestLeavesTheActiveSetIsSourceBound' ],
    [ PreparedTaskDropped              => 'idleQueueStartsATask',      'everyTaskReachesThePoolIsSourceBound' ],
    [ PublishedJobStaysUnfinished      => 'idleQueueStartsATask',      'everyTaskReachesThePoolIsSourceBound' ],
    [ WaitingJobReplaced               => 'everyJobIsTakenOnce',       'spreadJobsKeepTheInventoryIsSourceBound' ],
    [ WaitingMutantPassedOver          => 'everyJobIsTakenOnce',       'spreadJobsKeepTheInventoryIsSourceBound' ],
    [ AnotherMutantPrepared            => 'everyJobIsTakenOnce',       'spreadJobsKeepTheInventoryIsSourceBound' ],
    [ InterruptionForgetsWaitingJobs   => 'everyJobIsTakenOnce',       'spreadJobsKeepTheInventoryIsSourceBound' ],
    [ IndexAdvancesInDeadCode          => 'tasksOfEveryJobAreBounded', 'recordAdvancesTheIndexIsSourceBound' ],
    [ AnotherTestReachesTheTask        => 'tasksOfEveryJobAreBounded', 'resultFollowsItsTaskIsSourceBound' ],
    [ KindChoosesTheSwitchOfAnOriginal => 'tasksOfEveryJobAreBounded', 'resultFollowsItsTaskIsSourceBound' ],
    [ OriginalCompilesWhereItsJobDoes  => 'tasksOfEveryJobAreBounded', 'resultFollowsItsTaskIsSourceBound' ],
    [
        FileCheckpointReturnsBeforeItsSave => 'poolStopsOnlyWhenIdle',
        'idlePoolWaitsOnlyForATask', 'checkpointPublishesWhenItMayWaitIsSourceBound'
    ],
    [
        DatabaseCheckpointReturnsBeforeItsWrite => 'poolStopsOnlyWhenIdle',
        'idlePoolWaitsOnlyForATask', 'checkpointPublishesWhenItMayWaitIsSourceBound'
    ],
    [
        FlushNeverLetsACheckpointWait => 'decliningCheckpointStaysPending',
        'idlePoolWaitsOnlyForATask', 'flushWaitsWhenNoTaskRunsIsSourceBound'
    ],
    [
        FlushRemovesACheckpointThatDeclined => 'decliningCheckpointStaysPending',
        'idlePoolWaitsOnlyForATask', 'flushWaitsWhenNoTaskRunsIsSourceBound'
    ],
    [
        TurnCountsItsCheckpointsBeforeTheFlush => 'decliningCheckpointStaysPending',
        'idlePoolWaitsOnlyForATask', 'flushWaitsWhenNoTaskRunsIsSourceBound'
    ],
    [
        StartForgetsTheOtherTasks => 'decliningCheckpointStaysPending',
        'idlePoolWaitsOnlyForATask', 'flushWaitsWhenNoTaskRunsIsSourceBound'
    ],
    [ KindRewrittenBeforeItsStep       => 'subroutinesKeepTheirReviewedTextIsSourceBound' ],
    [ JobCopiedBeforeItsRecord         => 'subroutinesKeepTheirReviewedTextIsSourceBound' ],
    [ SaveSwapsItsArguments            => 'subroutinesKeepTheirReviewedTextIsSourceBound' ],
    [ InterruptionLeavesItsCheckpoints => 'subroutinesKeepTheirReviewedTextIsSourceBound' ],
    [ WaitingTaskDropped               => 'subroutinesKeepTheirReviewedTextIsSourceBound' ],
    [ PoolLeavesAfterItsFirstTask      => 'subroutinesKeepTheirReviewedTextIsSourceBound' ],
    [ ReturnJoinedToItsValue           => 'subroutinesKeepTheirReviewedTextIsSourceBound' ],
  )
{
    my ( $variant, @obligations ) = @$case;

    # Every counterexample edits a reviewed subroutine, so each one also fails the theorem of the reviewed text.
    my %required = map { $_ => 1 } @obligations, 'subroutinesKeepTheirReviewedTextIsSourceBound';
    rejects_at( $variant, 'JobProgress', \&job_progress_rules, $job_progress_declaration, [ sort keys %required ] );
}

# The container receives two processors, so two workers share the counterexamples.
my @counterexample_failures = check_counterexamples(2);
say 'Lean time by module, summed over the workers:';
for my $module ( sort { $spent{$b}{ticks} <=> $spent{$a}{ticks} || $a cmp $b } keys %spent ) {
    my ( $runs, $ticks ) = $spent{$module}->@{qw(runs ticks)};
    printf "  %-48s %4d runs %8.2f s\n", $module, $runs, $ticks / $TICKS;
}
my $run_ticks = elapsed_ticks() - $run_started;
printf "Wall time of the proof check: %.2f s\n", $run_ticks / $TICKS;
chdir $inputs or die "leave $work: $!";
die join( "\n\n", @counterexample_failures ) . "\n" if @counterexample_failures;
