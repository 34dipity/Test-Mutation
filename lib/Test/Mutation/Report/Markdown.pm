package Test::Mutation::Report::Markdown;
use v5.36;
use Types::Standard qw(ArrayRef InstanceOf Maybe Num Str);
use Type::Params    qw(signature_for);
use Test::Mutation::Report::Results;
use Test::Mutation::Status;
use Test::Mutation::Types qw(Change);

our $VERSION = '0.001';

my $RESULT  = InstanceOf ['Test::Mutation::Result'];
my @COLUMNS = qw(ID Location Mutator Change);
my @KINDS   = (
    [ new        => 'New undetected changes' ],
    [ undecided  => 'Changes without a verdict now' ],
    [ detected   => 'Changes that tests detect now' ],
    [ suppressed => 'Changes suppressed now' ],
    [ removed    => 'Changes no longer present' ],
    [ remaining  => 'Remaining undetected changes' ],
);

signature_for escaped => ( positional => [Str], returns => Str );

sub escaped ($text) {
    return $text =~ s/([&<>|\x60*_\[\]\\\r\n])/sprintf('&#%d;', ord $1)/ger;
}

signature_for row => ( positional => [ ArrayRef [Str] ], returns => Str );

sub row ($cells) {
    return '| ' . join( ' | ', map { escaped($_) } $cells->@* ) . ' |';
}

signature_for score => ( positional => [$RESULT], returns => Str );

sub score ($result) {
    my $tally = $result->tally;
    return 'Score: none' if !defined $tally->{score};
    my $noun = $tally->{valid} == 1 ? 'valid mutant' : 'valid mutants';
    return sprintf 'Score: **%.1f%%** (%d of %d %s)', $tally->{score}, $tally->{counts}{Killed}, $tally->{valid}, $noun;
}

signature_for overview => ( positional => [ $RESULT, Maybe [Num] ], returns => Str );

sub overview ( $result, $floor ) {
    my ( $scope, $undetected ) = Test::Mutation::Report::Results::overview($result)->@*;
    my @statuses = Test::Mutation::Status::rows()->@*;
    my $counts   = $result->tally->{counts};
    return join "\n", '## Mutation testing', q{}, escaped($scope), $undetected,
      Test::Mutation::Report::Results::decision( $result, $floor )->@*, q{}, score($result), q{},
      _table( [ map { ucfirst $_->word } @statuses ], [ map { $counts->{ $_->name } } @statuses ] ), q{};
}

sub _table ( $columns, @rows ) {
    return map { row($_) } $columns, [ ('---') x $columns->@* ], @rows;
}

signature_for render =>
  ( positional => [ $RESULT, Maybe [ ArrayRef [Change] ], { default => undef } ], returns => Str );

sub render ( $result, $changes ) {
    my $floor = $result->min_score;
    my @files = map { $_->{cells} } Test::Mutation::Report::Results::files($result)->@*;
    my ($new) = grep { $_->{change} eq 'new' } @{ $changes || [] };
    my $next =
      $new
      ? 'Next: mutation show ' . $new->{after}{mutant}->id
      : Test::Mutation::Report::Results::next_step( $result, $floor );
    return join "\n", overview( $result, $floor ),
      ( $changes ? _by_change($changes) : _by_status($result) ),
      _section( 'Files', Test::Mutation::Report::Results::columns(), @files ),
      _notes( $result, $changes || [] ), "$next\n";
}

sub _by_status ($result) {
    my @sections;
    for my $status ( grep { defined $_->heading } Test::Mutation::Status::rows()->@* ) {
        my @entries = grep { $_->{status} eq $status->name } $result->entries->@*;
        push @sections, _section( $status->heading, \@COLUMNS, map { _cells($_) } @entries );
    }
    return @sections;
}

sub _by_change ($changes) {
    my @sections;
    for my $kind (@KINDS) {
        my ( $name, $heading ) = $kind->@*;
        my @rows = map { _compared($_) } grep { $_->{change} eq $name } $changes->@*;
        push @sections, _section( $heading, [ @COLUMNS, qw(Before Now) ], @rows );
    }
    return @sections;
}

sub _compared ($change) {
    my ( $before, $after ) = $change->@{qw(before after)};
    return [ _cells( $after || $before )->@*, map { $_ ? $_->{status} : q{-} } $before, $after ];
}

sub _notes ( $result, $changes ) {
    my $unmeasured = grep { $_->{change} eq 'unmeasured' } $changes->@*;
    my @notes      = (
        ( map { "original test failed: $_->{test}" } $result->baseline_failures->@* ),
        Test::Mutation::Report::Results::notes($result)->@*,
        ( $unmeasured ? "earlier changes not measured now: $unmeasured" : () ),
    );
    return @notes ? join( "\n", '### Notes', q{}, ( map { '- ' . escaped($_) } @notes ), q{} ) : ();
}

sub _section ( $heading, $columns, @rows ) {
    return @rows ? join( "\n", "### $heading", q{}, _table( $columns, @rows ), q{} ) : ();
}

sub _cells ($entry) {
    my $mutant = $entry->{mutant};
    return [ $mutant->id, join( q{:}, $mutant->path, $mutant->from->@* ), $mutant->mutator, $mutant->description ];
}

1;

__END__

=head1 NAME

Test::Mutation::Report::Markdown - render a result as Markdown

=head1 FUNCTIONS

=head2 escaped

Returns a text whose characters start no markup and end no cell of a table.

=head2 row

Returns one row of a table with an escaped cell for each text.

=head2 score

Returns the sentence that states the score.

=head2 overview

Returns the scope, the decision about the minimum score, the score, and the count of every status.

=head2 render

Returns the overview, a table for each status whose changes need attention, the table of the files, and the next step.
The notes before the next step name the original tests that failed, the warnings, and the files that the run skipped.
Unlike the summary of L<Test::Mutation::Report::GitHub>, the report lists every such change.
The changes of L<Test::Mutation::Report::Comparison> replace the tables of the statuses with one table for each kind of change.

=cut
