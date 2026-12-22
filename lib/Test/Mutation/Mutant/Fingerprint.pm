package Test::Mutation::Mutant::Fingerprint;
use v5.36;
use Types::Standard qw(InstanceOf Str);
use Type::Params    qw(signature_for);
use Test::Mutation::Store::Key;

our $VERSION = '0.001';

signature_for of_site => ( positional => [ InstanceOf ['Test::Mutation::Mutant'], Str ], returns => Str );

sub of_site ( $mutant, $source ) {
    my ( $start, $end ) = ( $mutant->start, $mutant->end );
    my $text  = "$source\n";
    my $first = rindex( $text, "\n", $start - 1 ) + 1;
    my $last  = index( $text, "\n", $end );
    my @lines = (
        substr( $text, $first, $start - $first ),
        substr( $text, $start, $end - $start ),
        substr( $text, $end,   $last - $end )
    );
    return Test::Mutation::Store::Key::digest( $mutant->path, $mutant->mutator, $mutant->replacement,
        map { s/^[ \t]+//mgr } @lines );
}

1;

__END__

=head1 NAME

Test::Mutation::Mutant::Fingerprint - recognize a mutant after its lines moved

=head1 SYNOPSIS

    my $site = Test::Mutation::Mutant::Fingerprint::of_site( $mutant, $source->text );

=head1 DESCRIPTION

The identifier of a mutant contains its offsets, so an edit before the mutant gives it another identifier.
The fingerprint contains the path, the mutator, the replacement, and the lines of the replaced text without their indentation.
A mutant therefore keeps its fingerprint while the edits stay on other lines or only indent its own lines.
Two mutants on lines with the same text share one fingerprint.

Saved verdicts and the C<testMutationSite/v1> fingerprints of a SARIF report hold these values, so a change of the digest needs another name in both.

=head1 FUNCTIONS

=head2 of_site

Returns the SHA-256 digest of the site of a mutant, from the mutant and the text of its source file.

=cut
