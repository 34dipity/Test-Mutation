package Patience;
use v5.36;

# A test waits this long in real time for an event that only a broken pool withholds.
# A measurement ends a test at four times its unmodified duration, and no sooner than at its smallest time limit.
# The patience is half of that smallest limit, so a test that adds one such wait to its unmodified duration ends inside its time limit.
# A mutant that silences one event then fails the test instead of exhausting the limit.
my $SECONDS = 5;

sub seconds () {
    return $SECONDS;
}

1;
