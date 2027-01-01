package Test::Mutation::Report::Results;
use v5.36;
use List::Util      qw(sum0);
use Types::Standard qw(ArrayRef Dict InstanceOf Int Maybe Num Str);
use Type::Params    qw(signature_for);
use Test::Mutation::Mutant::Refusal;
use Test::Mutation::NativePath;
use Test::Mutation::Outcome;
use Test::Mutation::Score;
use Test::Mutation::Status;
use Test::Mutation::Types qw(Change Entry);

our $VERSION = '0.001';

my @scored = grep { $_->role ne 'outside' } Test::Mutation::Status::rows()->@*;
my $RESULT = InstanceOf ['Test::Mutation::Result'];
my $FILE   = Dict [ path => Str, entries => ArrayRef [Entry], cells => ArrayRef [Str] ];
my %ENDING = (
    pass     => 'passed',
    fail     => 'failed',
    timeout  => 'exceeded its time limit',
    overflow => 'exceeded its output limit',
);

signature_for heading => ( positional => [ InstanceOf ['Test::Mutation::Mutant'] ], returns => Str );

sub heading ($mutant) {
    my $place = join q{:}, Test::Mutation::NativePath::text( $mutant->path ), $mutant->from->@*;
    return join q{  }, $mutant->id, $place, $mutant->mutator, $mutant->description;
}

signature_for counted => ( positional => [ Int, Str ], returns => Str );

sub counted ( $count, $noun ) {
    return "$count $noun" . ( $count == 1 ? q{} : 's' );
}

signature_for explanation => ( positional => [Entry], returns => ArrayRef [Str] );

sub explanation ($entry) {
    my ( $status, $detail ) = $entry->@{qw(status detail)};
    my ( $by, @reached ) =
      map { defined $_ ? Test::Mutation::NativePath::text($_) : undef } $entry->{by}, $entry->{covered_by}->@*;
    my @lines;
    push @lines, 'Reason: ' . ( defined $detail ? $detail : Test::Mutation::Status::of($status)->description )
      if $status ne 'Killed';
    push @lines, 'Reached by: ' . ( join( q{, }, @reached ) || 'no test' );
    push @lines, ( $status eq 'Killed' ? 'Killed by' : 'Deciding test' ) . ": $by" if defined $by;
    my @attempts = map { _attempt($_) } @{ $entry->{observations} || [] };
    for my $name (qw(First Second)) {
        my $attempt = shift @attempts;
        push @lines, "$name attempt: $attempt" if $attempt;
    }
    return \@lines;
}

sub _attempt ($observations) {
    my ( %passed, @ended );
    for my $observed (@$observations) {
        my $ending = $ENDING{ $observed->{result} } . ( $observed->{served} ? q{} : ' without loading the mutant' );
        if ( $observed->{result} eq 'pass' ) { $passed{$ending}++ }
        else { push @ended, Test::Mutation::NativePath::text( $observed->{test} ) . " $ending" }
    }
    return join q{, }, ( map { counted( $passed{$_}, 'test' ) . " $_" } sort keys %passed ), @ended;
}

signature_for files => ( positional => [$RESULT], returns => ArrayRef [$FILE] );

sub files ($result) {
    my %groups = map { $_ => [] } ( keys $result->sources->%*, map { $_->{path} } $result->problems->@* );
    push $groups{ $_->{mutant}->path }->@*, $_ for $result->entries->@*;
    my @files;
    for my $path ( sort keys %groups ) {
        my $entries = $groups{$path};
        my $tally   = Test::Mutation::Score::tally( [ map { $_->{status} } @$entries ] );
        my $counts  = $tally->{counts};
        my $score   = defined $tally->{score} ? sprintf( '%.1f%%', $tally->{score} ) : 'none';
        my @other   = map { "$counts->{ $_->name } " . $_->word }
          grep { $_->role eq 'outside' && $counts->{ $_->name } } Test::Mutation::Status::rows()->@*;
        my @cells =
          ( $score, ( map { $counts->{ $_->name } } @scored ), ( @other ? join( ', ', @other ) : q{-} ) );
        push @files,
          { path => $path, entries => $entries, cells => [ Test::Mutation::NativePath::text($path), @cells ] };
    }
    return \@files;
}

signature_for columns => ( positional => [], returns => ArrayRef [Str] );

sub columns () {
    return [ 'File', 'Score', ( map { ucfirst $_->word } @scored ), 'Other' ];
}

signature_for overview => ( positional => [$RESULT], returns => ArrayRef [Str] );

sub overview ($result) {
    my $selection = $result->selection;
    my @scope;
    push @scope, 'previously undetected mutants' if $selection->{undetected};
    if ( !$selection->{undetected} && $selection->{mutants} ) {
        my @names = $selection->{mutants}->@*;
        push @scope, @names == 1 ? "mutant $names[0]" : scalar(@names) . ' selected mutants';
    }
    push @scope, 'changes since ' . Test::Mutation::NativePath::text( $selection->{since} )
      if defined $selection->{since};
    for my $path ( sort keys %{ $selection->{paths} || {} } ) {
        my $name  = Test::Mutation::NativePath::text($path);
        my @lines = map { $_->[0] == $_->[1] ? $_->[0] : join q{-}, @$_ } $selection->{paths}{$path}->@*;
        push @scope, @lines ? $name . q{:} . join( q{,}, @lines ) : $name;
    }
    my $scope = @scope ? join( ', ', @scope ) : 'configured sources';
    $scope = 'shard ' . $result->shard . " of $scope" if defined $result->shard;
    my $counts = $result->tally->{counts};
    my $gaps   = sum0 map { $counts->{ $_->name } } grep { $_->role eq 'undetected' } @scored;
    my $observed =
        $result->baseline_failures->@* ? 'unknown (original tests failed)'
      : defined $result->interrupted   ? "$gaps observed before interruption"
      :                                  $gaps;
    return [ "Scope: $scope", "Undetected: $observed" ];
}

signature_for decision => ( positional => [ $RESULT, Maybe [Num] ], returns => ArrayRef [Str] );

sub decision ( $result, $floor ) {
    my $assessment = Test::Mutation::Outcome::assessment( $result, $floor );
    my @lines      = ("Result: $assessment->{outcome}");
    push @lines, "Gate: $assessment->{gate} (minimum $floor%)" if defined $floor;
    return \@lines;
}

signature_for notes => ( positional => [$RESULT], returns => ArrayRef [Str] );

sub notes ($result) {
    return _noted( $result->warnings, $result->problems );
}

sub _noted ( $warnings, $problems ) {
    my @skipped = map { Test::Mutation::NativePath::text("skipped $_->{path}: ") . $_->{problem} } @$problems;
    return [ ( map { "warning: $_" } @$warnings ), @skipped ];
}

signature_for omissions => ( positional => [ InstanceOf ['Test::Mutation::Selection'] ], returns => ArrayRef [Str] );

sub omissions ($selection) {
    my %count;
    $count{ $_->{rule} }++ for $selection->rejected->@*;
    my @lines =
      map { "  $count{$_}  " . Test::Mutation::Mutant::Refusal::reason($_) }
      grep { $count{$_} } Test::Mutation::Mutant::Refusal::rules()->@*;
    unshift @lines, counted( scalar $selection->rejected->@*, 'change' ) . ' not made:' if @lines;
    my @warnings = map { Test::Mutation::NativePath::text($_) } $selection->warnings->@*;
    return [ @lines, _noted( \@warnings, $selection->unanalyzed )->@* ];
}

signature_for caveats =>
  ( positional => [ $RESULT, ArrayRef [Change], { default => sub { [] } } ], returns => ArrayRef [Str] );

sub caveats ( $result, $changes ) {
    my @failed =
      map { Test::Mutation::NativePath::text("original test failed: $_->{test}") } $result->baseline_failures->@*;
    my $unmeasured = grep { $_->{change} eq 'unmeasured' } $changes->@*;
    return [ @failed, notes($result)->@*, ( $unmeasured ? "earlier changes not measured now: $unmeasured" : () ) ];
}

signature_for next_step => ( positional => [ $RESULT, Maybe [Num], { default => undef } ], returns => Str );

sub next_step ( $result, $floor ) {
    return 'Next: rerun the interrupted measurement' if defined $result->interrupted;
    return 'Next: mutation baseline'                 if $result->baseline_failures->@*;
    for my $row ( grep { defined $_->heading } Test::Mutation::Status::rows()->@* ) {
        my ($entry) = grep { $_->{status} eq $row->name } $result->entries->@*;
        return 'Next: mutation show ' . $entry->{mutant}->id if $entry;
    }
    return 'Next: resolve the reported source problems and rerun mutation' if $result->problems->@*;
    return 'Next: merge the shard reports with mutation merge FILE...'     if defined $result->shard;
    return 'Next: mutation list'                                           if !defined $result->tally->{score};
    return 'Next: rerun mutation when the source or tests change'          if defined $floor;
    return 'Next: mutation run --min-score 100';
}

1;

__END__

=head1 NAME

Test::Mutation::Report::Results - present measured changes by source file

=head1 FUNCTIONS

=head2 heading

Returns the identifier, location, mutator name and description of a change.

=head2 counted

Returns a number with its noun, which takes the plural for every number but one.

=head2 explanation

Returns the lines that explain the result of one change: its reason, the tests that reach the line, the deciding test, and the outcome of each attempt.
An attempt counts the tests that passed and names every other one.

=head2 files

Returns the file paths in order, their entries and the cells of the score table.

=head2 columns

Returns the column headings of the file table.

=head2 overview

Returns the selected sources, lines, or identifiers and the number of observed gaps.

=head2 decision

Returns the measured outcome and the requested threshold decision.

=head2 notes

Returns the warnings of the run and the source files that it skipped, each with its reason.

=head2 omissions

Returns what the analysis of a selection made no mutant of: the number of refused changes under each reason, the files with places left out, and the skipped files.

=head2 caveats

Returns what limits the conclusions from a result: the original tests that failed, the notes, and the number of earlier changes that a comparison leaves unmeasured.

=head2 next_step

Returns a next step based on the result, including an identifier when the developer can inspect a change.

=cut
