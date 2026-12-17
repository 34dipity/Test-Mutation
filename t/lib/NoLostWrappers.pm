package NoLostWrappers;
use strict;
use warnings;
use Scalar::Util ();

# The harness loads this module into every test process through HARNESS_PERL_SWITCHES.
# A signature check of Type::Params puts a stub into the glob of its sub, and the stub assigns the compiled sub to that glob at each of its calls.
# A wrapper that a test puts into the glob and that calls a reference to the stub misses every call after its first one.
# A stub that finds another sub in its glob fails the test file, so a wrapper meets every call that its test names.
# A test takes the sub that its wrapper calls from Wrapped::inner, which leaves the glob as its call found it.
# The module keeps every stub, so no later sub takes the address of one of them.

my $owner    = $$;
my $switches = $ENV{HARNESS_PERL_SWITCHES};
my ( %stub, %lost );

# Processes that the test starts, such as a nested prove in a fixture project, run without this module and its library.
# The library switch goes first and whole, since its directory can hold a space.
if ( defined $switches && $switches =~ /-MNoLostWrappers\b/ ) {
    ( my $library = $INC{'NoLostWrappers.pm'} ) =~ s{/NoLostWrappers[.]pm\z}{};
    ( my $others  = $switches )                 =~ s{(?:\A|\s)-Mlib=\Q$library\E(?=\s|\z)}{ }g;
    my @kept = grep { $_ ne '-MNoLostWrappers' } split q{ }, $others;
    if (@kept) { $ENV{HARNESS_PERL_SWITCHES} = join q{ }, @kept }    ## no critic (Variables::RequireLocalizedPunctuationVars)
    else       { delete $ENV{HARNESS_PERL_SWITCHES} }
}

sub _current {
    my ($name) = @_;
    no strict 'refs';                                                ## no critic (TestingAndDebugging::ProhibitNoStrict)
    return defined &{$name} ? \&{$name} : undef;
}

# The file and the first line of a sub, for the report.
sub _place {
    my ($code) = @_;
    my $place = eval {
        require B;
        my $object = B::svref_2object($code);
        my $start  = $object->START;
        join ' line ', $object->FILE, $start->can('line') ? $start->line : 0;
    };
    return defined $place ? $place : 'an unknown file';
}

# The number of checked subs that the module watches, for the test that counts those of the library.
sub watched {
    return scalar keys %stub;
}

# A shim test runs on an interpreter without Type::Params, and the module then watches nothing.
if ( eval { require Type::Params; 1 } ) {
    my $name_sub = \&Type::Params::set_subname;

    # Type::Params names a stub after its sub, between a prefix and a suffix that the environment can set.
    my $prefix = Type::Params->can('SIGNATURE_SUBNAME_PREFIX') ? length Type::Params::SIGNATURE_SUBNAME_PREFIX() : 0;
    my $suffix = Type::Params->can('SIGNATURE_SUBNAME_SUFFIX') ? length Type::Params::SIGNATURE_SUBNAME_SUFFIX() : 0;
    no warnings qw(redefine prototype);
    *Type::Params::set_subname = sub ($$) {
        my ( $name, $code ) = @_;
        my $sub    = substr $name, $prefix, length($name) - $prefix - $suffix;
        my $caller = ( caller 1 )[3];
        if ( defined $caller && $caller eq 'Type::Params::signature_for' ) {
            $stub{$sub} = $code;
        }
        elsif ( defined $stub{$sub} && $$ == $owner ) {
            my $current = _current($sub);
            my $address = defined $current ? Scalar::Util::refaddr($current) : 0;
            $lost{ "$sub took the sub of " . _place($current) }++
              if $address
              && $address != Scalar::Util::refaddr( $stub{$sub} )
              && $address != Scalar::Util::refaddr($code);
        }
        return $name_sub->( $name, $code );
    };
}

# A forked child keeps its own exit status, so only the test process itself fails.
END {
    if ( $$ == $owner && %lost ) {
        print STDERR "# A call of $_ out of the glob.\n" for sort keys %lost;
        print STDERR "# A wrapper calls the sub that Wrapped::inner returns.\n";
        $? = 255 if !$?;    ## no critic (Variables::RequireLocalizedPunctuationVars)
    }
}

1;
