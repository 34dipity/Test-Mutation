package Test::Mutation::NativePath;
use v5.36;
use Encode          ();
use Types::Standard qw(ArrayRef CodeRef Defined HashRef Maybe Slurpy Str);
use Type::Params    qw(signature_for);
use Test::Mutation::Try;

our $VERSION = '0.001';

my $RECORD = HashRef [ Maybe [Defined] ];

signature_for bytes => ( positional => [Str], returns => Str );

sub bytes ($value) {
    if ( $^O eq 'MSWin32' ) {
        require Test::Mutation::Windows::Path;
        return Test::Mutation::Windows::Path::native($value);
    }
    return $value unless utf8::is_utf8($value);
    return Encode::encode_utf8($value);
}

signature_for bytes_or_text => ( positional => [Str], returns => Str );

sub bytes_or_text ($value) {
    my $name = Test::Mutation::Try::attempt( sub { return bytes($value) } );
    return exists $name->{value} ? $name->{value} : $value;
}

signature_for literal => ( positional => [Str], returns => Str );

sub literal ($value) {
    my $hex = unpack 'H*', bytes($value);
    return 'CORE::pack(q{H*},q{' . $hex . '})';
}

signature_for text => ( positional => [Str], returns => Str );

sub text ($bytes) {
    return $bytes if utf8::is_utf8($bytes) || $bytes !~ /[^\x00-\x7f]/;
    my $encoding = 'UTF-8';
    if ( $^O eq 'MSWin32' ) {
        require Win32;
        $encoding = 'cp' . Win32::GetACP();
    }
    my $text = Encode::decode( $encoding, $bytes, Encode::PERLQQ );
    return $text . join q{}, map { sprintf '\\x%02X', ord } split //, $bytes;
}

signature_for output => ( positional => [Str], returns => Str );

sub output ($bytes) {
    my @lines = split /^/m, $bytes;
    for my $line (@lines) {
        my $rest = $line;
        my $text = Encode::decode( 'UTF-8', $rest, Encode::FB_QUIET );
        $line = length $rest ? text($line) : $text;
    }
    return join q{}, @lines;
}

signature_for to_report => ( positional => [Str], returns => Str );

sub to_report ($name) {
    $name =~ s/\\(?=x[0-9A-F]{2})/\\x5C/g if $^O ne 'MSWin32';
    return text($name);
}

signature_for from_report => ( positional => [Str], returns => Str );

sub from_report ($text) {
    utf8::upgrade($text);
    return bytes_or_text($text) if $^O eq 'MSWin32';
    return bytes($text) =~ s/\\x([0-9A-F]{2})/chr hex $1/gre;
}

signature_for remembered => ( positional => [CodeRef], returns => CodeRef );

sub remembered ($change) {
    my %made;
    return sub ($name) { return $made{$name} //= $change->($name) };
}

signature_for convert => ( positional => [ $RECORD, CodeRef, Slurpy [ ArrayRef [Str] ] ], returns => $RECORD );

sub convert ( $record, $change, $fields ) {
    for my $field ( grep { defined $record->{$_} } @$fields ) {
        my $held = $record->{$field};
        $record->{$field} =
            ref $held eq 'ARRAY' ? [ map { $change->($_) } @$held ]
          : ref $held eq 'HASH'  ? { map { ( $change->($_) => $held->{$_} ) } keys %$held }
          :                        $change->($held);
    }
    return $record;
}

signature_for restore => ( positional => [ $RECORD, Slurpy [ ArrayRef [Str] ] ], returns => $RECORD );

sub restore ( $record, $fields ) {
    return convert( $record, \&_one_byte_each, @$fields );
}

sub _one_byte_each ($name) {
    utf8::downgrade( $name, 1 );
    return $name;
}

1;

__END__

=head1 NAME

Test::Mutation::NativePath - convert Perl paths to native filesystem bytes

=head1 FUNCTIONS

=head2 bytes

Preserves byte paths and converts character paths to the platform's native filesystem bytes.
POSIX uses UTF-8, and Windows uses the active ANSI code page.

=head2 literal

Returns Perl source that reconstructs the native path bytes from hexadecimal.

=head2 bytes_or_text

Returns the native bytes of a name, or its characters when the active code page cannot write the name.

=head2 text

Returns the characters of native filesystem bytes, for a sentence or a display.
A string of characters stays as it is, and a byte that the platform's encoding cannot read becomes C<\xHH>.

=head2 output

Returns the characters of what a program printed.
A line that is not UTF-8 reads as native bytes, because a program on Windows may print names in the active code page.

=head2 to_report, from_report

    my $name = Test::Mutation::NativePath::to_report($path);
    my $path = Test::Mutation::NativePath::from_report($name);

Convert a path between its native bytes and the characters that a saved report holds.
On POSIX, a report writes a byte outside UTF-8 as C<\xHH> and the backslash of such a sequence as C<\x5C>.
On Windows, a name that the active code page cannot write stays as characters.

=head2 remembered

    my $shown = Test::Mutation::NativePath::remembered( \&Test::Mutation::NativePath::to_report );

Returns a function with the results of the callback that calls it once for each name.

=head2 convert

    Test::Mutation::NativePath::convert( $record, \&Test::Mutation::NativePath::text, qw(path includes files) );

Replaces each name in the given fields of a record by what the callback returns for it, and returns the record.
A field holds one name, an array of names, or a hash with names as its keys.

=head2 restore

    Test::Mutation::NativePath::restore( $record, qw(path includes files) );

Turns the names in the given fields of a decoded record back into native filesystem bytes and returns the record.
JSON and the database return each byte of a name as one character, and Perl would open such a name as another file.

=cut
