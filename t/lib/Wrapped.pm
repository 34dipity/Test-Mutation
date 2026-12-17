package Wrapped;
use v5.36;

# A test puts a wrapper into the glob of a library sub, and the wrapper calls the sub that the glob held before.
# A sub with a signature check starts as a stub that assigns its compiled sub to the glob at each of its calls.
# A plain reference to the stub therefore takes the wrapper out of the glob at the first call of the wrapper.
# inner returns the sub for the wrapper to call: a call holds the first sub in the glob for its own length alone, so the wrapper is back afterwards.
# A call that the library sub makes through its own glob in that time runs without the wrapper.
sub inner ($glob) {
    my $code = *{$glob}{CODE} or die "the glob holds no sub\n";
    return sub {
        local *{$glob} = $code;
        return $code->(@_);
    };
}

1;
