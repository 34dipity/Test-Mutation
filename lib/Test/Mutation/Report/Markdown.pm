package Test::Mutation::Report::Markdown;
use v5.36;
use Types::Standard qw(ArrayRef InstanceOf Maybe Num Str);
use Type::Params    qw(signature_for);
use Test::Mutation::Report::Results;
use Test::Mutation::Status;

our $VERSION = '0.001';

my $RESULT = InstanceOf ['Test::Mutation::Result'];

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

=cut
