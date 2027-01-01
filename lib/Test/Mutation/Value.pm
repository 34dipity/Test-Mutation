package Test::Mutation::Value;
use v5.36;
use Moo::Role;

our $VERSION = '0.001';

# Moo keeps the arguments that a class takes with the maker of its constructor, and offers no other reader.
sub BUILDARGS ( $class, %given ) {
    my $specs   = Moo->_constructor_maker_for($class)->all_attribute_specs;                     ## no critic (Subroutines::ProtectPrivateSubs)
    my @unknown = sort grep { !$specs->{$_} || !defined $specs->{$_}{init_arg} } keys %given;
    return \%given if !@unknown;

    # The catalog is itself a class with this role, so it loads when a class first needs a message.
    require Test::Mutation::Message;
    die Test::Mutation::Message::text_of( 'class-argument-unknown', class => $class, names => join q{, }, @unknown )
      . "\n";
}

1;

__END__

=head1 NAME

Test::Mutation::Value - the role of a value that refuses an argument it lacks

=head1 SYNOPSIS

    package Test::Mutation::Shape;
    use Moo;
    with 'Test::Mutation::Value';

=head1 DESCRIPTION

A class that composes the role takes its arguments as a list of names and values.
Its constructor dies when it gets an argument that names none of its attributes.
An attribute takes its value under its own name, and an attribute with an undefined C<init_arg> takes none.
The error is a defect of the code that builds the value, so its message comes from the catalog as an internal error.
Every class of the library composes the role, so a misspelt name fails where it is written.
The check runs before the object exists, so a refused call leaves nothing for a destructor to clean up.
It is the C<BUILDARGS> of the class, and a class with a C<BUILDARGS> of its own would lose it.

=cut
