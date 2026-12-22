package Test::Mutation::Report::Markdown;
use v5.36;
use Types::Standard qw(ArrayRef Str);
use Type::Params    qw(signature_for);

our $VERSION = '0.001';

signature_for escaped => ( positional => [Str], returns => Str );

sub escaped ($text) {
    return $text =~ s/([&<>|\x60*_\[\]\\\r\n])/sprintf('&#%d;', ord $1)/ger;
}

signature_for row => ( positional => [ ArrayRef [Str] ], returns => Str );

sub row ($cells) {
    return '| ' . join( ' | ', map { escaped($_) } $cells->@* ) . ' |';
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

=cut
