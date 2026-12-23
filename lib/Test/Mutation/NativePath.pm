package Test::Mutation::NativePath;
use v5.36;
use Encode          ();
use Types::Standard qw(ArrayRef HashRef Slurpy Str);
use Type::Params    qw(signature_for);

our $VERSION = '0.001';

signature_for bytes => ( positional => [Str], returns => Str );

sub bytes ($value) {
    if ( $^O eq 'MSWin32' ) {
        require Test::Mutation::Windows::Path;
        return Test::Mutation::Windows::Path::native($value);
    }
    return $value unless utf8::is_utf8($value);
    return Encode::encode_utf8($value);
}

signature_for literal => ( positional => [Str], returns => Str );

sub literal ($value) {
    my $hex = unpack 'H*', bytes($value);
    return 'CORE::pack(q{H*},q{' . $hex . '})';
}

signature_for restore => ( positional => [ HashRef, Slurpy [ ArrayRef [Str] ] ], returns => HashRef );

sub restore ( $record, $fields ) {
    for my $field ( grep { defined $record->{$_} } @$fields ) {
        my $held = $record->{$field};
        $record->{$field} =
            ref $held eq 'ARRAY' ? [ map { _one_byte_each($_) } @$held ]
          : ref $held eq 'HASH'  ? { map { ( _one_byte_each($_) => $held->{$_} ) } keys %$held }
          :                        _one_byte_each($held);
    }
    return $record;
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

=head2 restore

    Test::Mutation::NativePath::restore( $record, qw(path includes files) );

Turns the names in the given fields of a decoded record back into native filesystem bytes and returns the record.
JSON and the database return each byte of a name as one character, and Perl would open such a name as another file.
A field holds one name, an array of names, or a hash with names as its keys.

=cut
