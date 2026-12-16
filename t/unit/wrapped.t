use v5.36;
use Test2::V0;
use Type::Params    qw(signature_for);
use Types::Standard qw(Int);
use lib 't/lib';
use Wrapped;

# A sub with a signature check starts as a stub of Type::Params, and the stub puts its compiled sub into the glob.
# A wrapper that calls a plain reference to the stub leaves the glob at its first call.
# Wrapped::inner returns the sub for a wrapper to call, and the wrapper stays in the glob for every call of its scope.
# Each subtest wraps a sub of its own, since a sub that ran once no longer starts as a stub.

signature_for twice => ( positional => [Int] );

sub twice ($number) { return 2 * $number }

signature_for context_of => ( positional => [Int] );

sub context_of ($number) { return wantarray ? 'list' : 'scalar' }

signature_for whole => ( positional => [Int] );

sub whole ($number) { return $number }

signature_for depth => ( positional => [Int] );

sub depth ($number) { return $number ? 1 + depth( $number - 1 ) : 0 }

sub unchecked ($number) { return -$number }

subtest 'a wrapper meets every call of its scope' => sub {
    my $inner = Wrapped::inner( \*twice );
    my @seen;
    {
        no warnings 'redefine';
        local *twice = sub ($number) { push @seen, $number; return $inner->($number) };
        is [ twice(1), twice(2), twice(3) ], [ 2, 4, 6 ], 'each call returns the value of the sub';
    }
    is \@seen,   [ 1, 2, 3 ], 'the wrapper met the three calls';
    is twice(4), 8,           'the glob holds its own sub after the scope of the wrapper';
    is \@seen,   [ 1, 2, 3 ], 'the wrapper met no call after its scope';
};

subtest 'a call keeps its context' => sub {
    my $inner = Wrapped::inner( \*context_of );
    no warnings 'redefine';
    local *context_of = sub { return $inner->(@_) };
    my @list   = context_of(1);
    my $scalar = context_of(1);
    is [ \@list, $scalar ], [ ['list'], 'scalar' ], 'the sub reads the context of the call of the wrapper';
};

subtest 'a call that the check refuses leaves the wrapper in the glob' => sub {
    my $inner = Wrapped::inner( \*whole );
    my $calls = 0;
    no warnings 'redefine';
    local *whole = sub { $calls++; return $inner->(@_) };
    ok dies { whole('one') }, 'the check refuses a value that is no integer';
    is whole(2), 2, 'the next call returns the value of the sub';
    is $calls,   2, 'the wrapper met both calls';
};

subtest 'a call of the sub through its own glob runs without the wrapper' => sub {
    my $inner = Wrapped::inner( \*depth );
    my @seen;
    no warnings 'redefine';
    local *depth = sub ($number) { push @seen, $number; return $inner->($number) };
    is [ depth(2), depth(1) ], [ 2, 1 ], 'each call returns the value of the sub';
    is \@seen,                 [ 2, 1 ], 'the wrapper met the calls of the test alone';
};

subtest 'a sub without a signature check keeps its wrapper too' => sub {
    my $inner = Wrapped::inner( \*unchecked );
    my $calls = 0;
    no warnings 'redefine';
    local *unchecked = sub { $calls++; return $inner->(@_) };
    is [ unchecked(1), unchecked(2) ], [ -1, -2 ], 'each call returns the value of the sub';
    is $calls,                         2,          'the wrapper met both calls';
};

subtest 'a glob without a sub is no source of a sub' => sub {
    like dies { Wrapped::inner( \*STDIN ) }, qr/\Athe glob holds no sub\n\z/, 'the helper names the empty glob';
};

done_testing;
