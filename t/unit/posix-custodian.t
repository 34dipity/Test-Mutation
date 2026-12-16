use v5.36;
use Test2::V0;
use Errno        ();
use File::Temp   ();
use POSIX        ();
use Scalar::Util ();
use Socket       ();
use lib 't/lib';
use Bounded;
use Capability;
use Patience;
use TerminalFrame;
use Test::Mutation::Pool::Posix;

Capability::need( 'posix-processes', $^O ne 'MSWin32', 'the POSIX custodian uses fork and local sockets' );

# A driver waits for the end of its custodian until a deadline, and a driver whose deadline never comes would hold this file.
# One start of the file waits a second for that deadline, so every start and finish runs under the patience as a bound that ends the file.
my $start  = Bounded::each_call( \*Test::Mutation::Pool::Posix::start,  Patience::seconds() );
my $finish = Bounded::each_call( \*Test::Mutation::Pool::Posix::finish, Patience::seconds() );

sub complete_command () {
    my $process = Test::Mutation::Pool::Posix::start( sub { POSIX::_exit(0) }, [] );
    return Test::Mutation::Pool::Posix::finish( TerminalFrame::arrived($process) );
}

# The last subtest waits out the patience of the tests when the custodian reports no session failure.
# The check of the read that ends a session stands first, so a custodian that takes another read for the end fails here at once.
subtest 'only the end of the session counts as an exit without a frame' => sub {
    socketpair my $driver, my $custodian, Socket::AF_UNIX(), Socket::SOCK_STREAM(), 0
      or die "create ended-session driver socket: $!";
    socketpair my $guard, my $session, Socket::AF_UNIX(), Socket::SOCK_STREAM(), 0
      or die "create ended-session session socket: $!";
    syswrite( $session, q{.} ) == 1 or die "make ended session readable: $!";
    my @kinds = qw(retry eof);
    my ( $status, @exits );
    no warnings 'redefine';
    local *Test::Mutation::Pool::Posix::_read = sub {    ## no critic (Variables::ProtectPrivateVars)
        die "the custodian read past the end of the session\n" unless @kinds;
        return { kind => shift @kinds };
    };
    local *Test::Mutation::Pool::Posix::_guard_unreported_session_exit = sub ( $handle, $pid ) {    ## no critic (Variables::ProtectPrivateVars)
        push @exits, $pid;
        return 23;
    };

    # The session stays readable, so a custodian that waits without a read would hold the test.
    local $SIG{ALRM} = sub { die "the custodian kept waiting after the end of the session\n" };
    alarm Patience::seconds();
    my $error = dies { $status = Test::Mutation::Pool::Posix->can('_guard_running')->( $custodian, $guard, 42 ) };
    alarm 0;
    is [ $error, $status ], [ undef, 23 ], 'the end of the session ends the custodian';
    is \@kinds,             [],            'a read that would block returns to the wait';
    is \@exits,             [42],          'the end of the session reports the exact session once';

    close $session   or die "close ended session: $!";
    close $guard     or die "close ended-session guard: $!";
    close $custodian or die "close ended-session custodian: $!";
    close $driver    or die "close ended-session driver: $!";
};

subtest 'the private custodian normalizes inherited child actions' => sub {
    {
        my $handled = 0;
        local $SIG{CHLD} = sub { $handled++ };
        is complete_command(), { status => 0, requested => 0 }, 'a custom handler cannot consume the custodian child';
        is $handled, 0, 'the held custodian exits during the explicit reap boundary';
    }
    {
        local $SIG{CHLD} = 'IGNORE';
        is complete_command(), { status => 0, requested => 0 }, 'SIG_IGN cannot auto-reap the held custodian';
    }
    {
        Capability::has( 'sa-nocldwait', POSIX->can('SA_NOCLDWAIT'), 'SA_NOCLDWAIT is unavailable' ) or return;
        my $previous = POSIX::SigAction->new;
        my $action   = POSIX::SigAction->new( sub { return }, POSIX::SigSet->new, POSIX::SA_NOCLDWAIT() );
        defined POSIX::sigaction( POSIX::SIGCHLD(), $action, $previous ) or die "install SA_NOCLDWAIT: $!";
        my ( $result, $error );
        $error = dies { $result = complete_command() };
        defined POSIX::sigaction( POSIX::SIGCHLD(), $previous ) or die "restore SIGCHLD: $!";
        is [ $error, $result ], [ undef, { status => 0, requested => 0 } ],
          'SA_NOCLDWAIT cannot auto-reap the held custodian';
    }
};

subtest 'ABORT before START cannot release the command' => sub {
    my $directory = File::Temp::tempdir( CLEANUP => 1 );
    my $marker    = "$directory/command-ran";
    my $primary   = do { local $! = Errno::EACCES(); "$!" };
    no warnings 'redefine';
    local *Test::Mutation::Pool::Posix::_partition_driver = sub {    ## no critic (Variables::ProtectPrivateVars)
        return Test::Mutation::Error::raise( 'pipe-unclosable', reason => $primary );
    };

    my $error = dies {
        Test::Mutation::Pool::Posix::start(
            sub {
                open my $record, '>', $marker or POSIX::_exit(125);
                close $record or POSIX::_exit(125);
                POSIX::_exit(0);
            },
            []
        );
    };

    is $error, object { call id => 'pipe-unclosable'; call message => match qr/\Q$primary\E/ },
      'the driver retains the primary partition failure';
    ok !-e $marker, 'the custodian consumes ABORT without forwarding START';
};

subtest 'a session failure after START reaches the driver as a terminal result' => sub {
    no warnings 'redefine';
    local *Test::Mutation::Pool::Posix::_supervise = sub { die "injected session failure\n" };    ## no critic (Variables::ProtectPrivateVars)
    my $process = Test::Mutation::Pool::Posix::start( sub { POSIX::_exit(0) }, [] );
    my $error   = dies { Test::Mutation::Pool::Posix::finish( TerminalFrame::arrived($process) ) };
    my $reason  = do { local $! = Errno::EIO(); "$!" };

    is $error, object {
        call id      => 'process-wait-failed';
        call message => match qr/\Q$reason\E/;
    }, 'the exact inner reap becomes a typed terminal failure';
};

# Each of the two subs puts its compiled signature check into its glob at the first call.
# A bound that such a call removed would leave every later call of the file without a limit.
ref_is \&Test::Mutation::Pool::Posix::start,  $start,  'the glob of the start holds the bounded sub after every case';
ref_is \&Test::Mutation::Pool::Posix::finish, $finish, 'the glob of the finish holds the bounded sub after every case';

done_testing;
