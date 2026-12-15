package ManualClock;
use v5.36;
use Time::HiRes ();
use Patience;

# A clock for the pool that stands still until the test moves it, so each deadline falls where the test puts it.
# Before each wait the clock offers the seconds and the handles of the wait to the next step of the test.
# A step may move the clock or release a test process, and it returns false to wait for a later wait.
# A wait whose seconds the moves used up ends at once with the handles that are ready.
# Any other wait blocks until a handle is ready, as the wait of a pool that only events wake.
# A wait that no event ends dies after the patience of the tests, so a silent pool fails its test instead of holding it.
# A pool that never ends dies after a number of waits, so a broken loop fails its test instead of hanging it.
# Time stands still between the steps, so a pool acts on every deadline that it reached and never waits for no time.
# A wait for no time is the turn of a loop without a wait, and it dies at once.

sub new ( $class, %arg ) {
    return bless {
        now      => defined $arg{at} ? $arg{at} : 0,
        steps    => [ ( $arg{steps} || [] )->@* ],
        asked    => [],
        limit    => defined $arg{limit}    ? $arg{limit}    : 1_000,
        patience => defined $arg{patience} ? $arg{patience} : Patience::seconds(),
      },
      $class;
}

sub now ($self) {
    return $self->{now};
}

# The patience runs on the real clock that no change of the wall time moves.
sub _real_time () {
    return Time::HiRes::clock_gettime( Time::HiRes::CLOCK_MONOTONIC() );
}

sub after_ready ( $path, $step, $patience = Patience::seconds() ) {
    return sub (@arguments) {
        my $until = _real_time() + $patience;
        until ( -s $path ) {
            die "no test process wrote $path\n" if _real_time() >= $until;
            Time::HiRes::sleep(0.005);
        }
        return $step->(@arguments);
    };
}

sub move ( $self, $seconds ) {
    $self->{now} += $seconds;
    return 1;
}

# The seconds that the pool asked for in each wait, in their order.
sub asked ($self) {
    return [ $self->{asked}->@* ];
}

# The steps that no wait took.
sub untaken ($self) {
    return scalar $self->{steps}->@*;
}

sub wait_for ( $self, $select, $seconds ) {
    push $self->{asked}->@*, $seconds;
    die "the pool waited more than $self->{limit} times\n" if $self->{asked}->@* > $self->{limit};
    die "the pool waited for no time\n"                    if $seconds <= 0;
    my $from = $self->{now};
    my $step = $self->{steps}[0];
    shift $self->{steps}->@*        if $step && $step->( $self, $seconds, $select );
    return [ $select->can_read(0) ] if $self->{now} - $from >= $seconds;

    # A signal ends a wait early without a handle, and the pool then asks again.
    my $until = _real_time() + $self->{patience};
    my @ready = $select->can_read( $self->{patience} );
    die "the pool waited $self->{patience} seconds for an event that did not come\n"
      if !@ready && _real_time() >= $until;
    return \@ready;
}

1;
