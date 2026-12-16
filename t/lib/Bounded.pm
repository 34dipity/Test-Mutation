package Bounded;
use v5.36;
use POSIX       ();
use Time::HiRes ();

my $STOPPED = "the bound stopped the code\n";
my $alarm =
  Time::HiRes::d_ualarm() || Time::HiRes::d_setitimer()
  ? \&Time::HiRes::alarm
  : sub ($seconds) { return alarm POSIX::ceil($seconds) };

# Runs the code under a limit of seconds.
# The answer is true and the values of the code when it ended, and false alone when the limit stopped it.
# A death of the code passes through, so the caller reads its reason.
sub ended ( $seconds, $code ) {
    my @values;
    my $ended = eval {
        local $SIG{ALRM} = sub { die $STOPPED };
        $alarm->($seconds);
        @values = $code->();
        $alarm->(0);
        1;
    };
    my $reason = $@;
    $alarm->(0);
    return ( 1, @values ) if $ended;
    die $reason           if $reason ne $STOPPED;
    return 0;
}

# Whether an error is the stop of the bound, which code that catches its own errors passes on to the bound.
sub stopped ($error) {
    return $error eq $STOPPED ? 1 : 0;
}

# Runs the code under a limit of seconds, and ends the whole process with a failing status once the limit passes.
# A stop that dies ends inside code that catches every error, and the end of a pool can wait on a clock that stands still.
# The stop therefore writes its cause and leaves the process without the cleanup of Perl.
# The code sees the context of the caller, and a death of the code passes through.
# An alarm of the caller starts again with the time that it had left, which only a POSIX alarm reports.
# On Windows the alarm ends busy code and a core sleep, but no code that loops over select or a sleep of Time::HiRes.
sub or_exit ( $seconds, $what, $code ) {
    my $cause = "$what did not return within $seconds s\n";
    my $list  = wantarray;
    my ( $outer, $returned, $reason, @values );
    {
        local $SIG{ALRM} = sub { POSIX::write( 2, $cause, length $cause ); POSIX::_exit(1) };
        $outer    = $alarm->($seconds);
        $returned = eval { @values = $list ? $code->() : scalar $code->(); 1 };
        $reason   = $@;
        $alarm->(0);
    }
    $alarm->($outer) if $outer;
    die $reason      if !$returned;
    return $list ? @values : $values[0];
}

# Replaces the sub of a glob by one that runs every call under the bound that ends the process, and returns the new sub.
# A sub can put another one into its glob at its first call, as a signature check that compiles late does.
# The glob therefore holds the first sub during a call alone, and the bounded sub again once the call ends.
sub each_call ( $glob, $seconds ) {
    my $code    = *{$glob}{CODE} or die "the glob holds no sub\n";
    my $what    = sprintf 'a call of %s::%s', *{$glob}{PACKAGE}, *{$glob}{NAME};
    my $bounded = sub (@arguments) {
        local *{$glob} = $code;
        return or_exit( $seconds, $what, sub { return $code->(@arguments) } );
    };
    no warnings 'redefine';
    *{$glob} = $bounded;
    return $bounded;
}

1;
