use v5.36;
use Test2::V0;
use lib 't/lib', 'xt/lib';
use Gate;
use ProofRules;
use Test::Mutation::Source;
use Test::Mutation::Tap ();

sub source_text ($path) {
    return Test::Mutation::Source::read_bytes($path);
}

my %SOURCE = map { $_ => source_text("lib/Test/Mutation/$_.pm") } qw(Tap Pool Runner Score);

sub rules_of (%altered) {
    my %input = ( %SOURCE, %altered );
    return eval { ProofRules::verdict_lean( @input{qw(Tap Pool Runner Score)} ) } || "no rules: $@";
}

subtest 'the verdict rules that let a run skip tests come from the source' => sub {
    my $rules = rules_of();
    my @bound =
      qw(detectorRestartsTheJob poolEndingIsRead scoreReadsTheRoles stopFirst tapFailureIsKept trialNeedsKilled);
    is [ $rules =~ /^def (\w+) :/mg ],               [ 'tap', @bound ], 'the sources give the rules outside the table';
    is [ $rules =~ /^def (\w+) : Bool := true$/mg ], \@bound,           'each rule is bound to the production source';
    like $rules, qr/^  heldBytes := \Q${\ Test::Mutation::Tap::held_bytes() }\E\n/m,
      'the proof input keeps the bound of the TAP reader';
    like $rules, qr/^    \| \.plan => \[\.planned, \.planned, \.failed, \.closed, \.failed, \.failed\]\n/m,
      'the proof input keeps the phases after a plan line';
};

subtest 'the proof gate checks the verdict model and its theorems' => sub {
    my $bound    = source_text('xt/proofs/Verdict.lean');
    my @theorems = (
        qw(stopAtFirstDecision neutralObservationsDecideNothing skippingATestThatNeverLoads timeoutBudget),
        qw(skippingATestThatNeverReaches scoreIgnoresTheRepresentative detectorKeepsUndetected),
        qw(productionVerdictRulesAreSourceBound),
    );
    like $bound, qr/^theorem \Q$_\E\b/m,                             "$_ is a theorem of the bound model" for @theorems;
    unlike source_text('xt/proofs/VerdictCore.lean'), qr/^import /m, 'the generic model imports no generated rule';

    my $runner = source_text('xt/bin/check-measurement-proofs');
    like $runner, qr{xt/proofs/\Q$_\E[.]lean}, "the proof runner includes $_"
      for qw(VerdictCore Verdict VerdictContracts);

    my $checker = source_text('xt/proofs/check.pl');
    like $checker, qr/verdict_rules\('VerdictRules'\)/, 'the checker compiles the production verdict rules';
    like $checker, qr/verify_axioms\( 'VerdictContracts', 'Verdict',/,
      'the checker verifies the axioms of the theorems';
    like $checker, qr/replayed\(qw\(VerdictCore VerdictRules Verdict VerdictContracts\)\)/,
      'the kernel replays the verdict model';
};

subtest 'the gate rejects a source that changes a verdict rule' => sub {
    my ( $stopped, $timed_out ) = (
        q[$task->{stop_on_failure} && Test::Mutation::Tap::failed_already( $slot->{tap} ) ? 'stopped'],
        q[$now >= $slot->{deadline}                                                       ? 'timed_out']
    );
    my ( $unheld, $held ) = map { "$_ ? 'record' : 'release'" } q[!defined $job->{detector}],
      q[defined $job->{detector}];
    my ( $record, $read, $sum ) =
      ( q[!defined $job->{restore_error}], q[$state->{phase} eq 'failed'], 'my $valid    = $detected' );
    my %case = (
        detectorRestartsTheJob => [ Runner => $unheld,                        $held ],
        poolEndingIsRead       => [ Runner => q[return 'overflow' if],        q[return 'pass' if] ],
        scoreReadsTheRoles     => [ Score  => "$sum + \$side{undetected};",   "$sum;" ],
        stopFirst              => [ Pool   => "$stopped\n      : $timed_out", "$timed_out\n      : $stopped" ],
        tapFailureIsKept       => [ Tap    => "$read || \$state->{bailed} ?", "$read ?" ],
        trialNeedsKilled       => [
            Runner => "$record\n      && Test::Mutation::Verdict::final( \$job->{verdict} ) eq 'Killed';",
            "$record;"
        ],
    );
    for my $rule ( sort keys %case ) {
        my ( $input, $before, $after ) = $case{$rule}->@*;
        my $altered = $SOURCE{$input};
        is( ( $altered =~ s/\Q$before\E/$after/g ), 1, "the change of $rule occurs once" );
        is [ rules_of( $input => $altered ) =~ /^def (\w+) : Bool := false$/mg ], [$rule],
          "the change breaks $rule alone";
    }
    Gate::checked( 'changed verdict rules', scalar keys %case, at_least => 6 );
};

done_testing;
