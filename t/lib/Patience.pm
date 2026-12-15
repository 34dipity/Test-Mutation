package Patience;
use v5.36;
use Time::HiRes ();

# A test waits this long in real time for an event that only a broken pool withholds.
# A measurement ends a test at four times its unmodified duration, and no sooner than at its smallest time limit.
# The patience is half of that smallest limit, so a test that adds one such wait to its unmodified duration ends inside its time limit.
# A mutant that silences one event then fails the test instead of exhausting the limit.
my $SECONDS = 5;

sub seconds () {
    return $SECONDS;
}

# A second wait of the patience would pass the smallest time limit, so a wait that ran out is the last of its process.
my $ran_out = 0;

# Waits by the real clock until the state holds, and answers whether it did.
# After a wait that ran out, each later wait of the process looks once.
sub reached ( $holds, $seconds = $SECONDS ) {
    my $until = Time::HiRes::clock_gettime( Time::HiRes::CLOCK_MONOTONIC() ) + ( $ran_out ? 0 : $seconds );
    until ( $holds->() ) {
        if ( Time::HiRes::clock_gettime( Time::HiRes::CLOCK_MONOTONIC() ) >= $until ) {
            $ran_out = 1;
            return 0;
        }
        Time::HiRes::sleep(0.01);
    }
    return 1;
}

1;
