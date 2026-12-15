use v5.36;
use Test2::V0;
use File::Temp  ();
use IO::Select  ();
use Time::HiRes ();
use lib 't/lib';
use Bounded;
use Capability;
use Gate;

# A harness that walks a corpus must end, whatever one input does.
# The bound turns a loop without an end into a result that the harness counts.

my $runs = 0;

sub bounded ( $seconds, $code ) {
    $runs++;
    return [ Bounded::ended( $seconds, $code ) ];
}

subtest 'code that ends gives its values' => sub {
    is bounded( 5, sub { return ( 2, 3 ) } ), [ 1, 2, 3 ], 'the values follow the answer';
    is bounded( 5, sub { return } ),          [1],         'no value is an end all the same';
    is bounded( 5, sub { return 0 } ),        [ 1, 0 ],    'a false value is an end all the same';
    my $calls = 0;
    is bounded( 0.2, sub { return ++$calls } ), [ 1, 1 ], 'a quick operation accepts a fractional limit';
    is $calls,                                  1,        'the bounded operation updates its caller';
};

subtest 'the bound rejects code that never ends' => sub {
    my $started = Time::HiRes::time();
    is bounded( 0.2, sub { 1 while 1 } ), [0], 'the loop is stopped';
    my $spent = Time::HiRes::time() - $started;
    ok $spent >= 0.2 && $spent < 5, 'after the limit, and soon';
    is bounded( 5, sub { return 'next' } ), [ 1, 'next' ], 'the next run starts with a fresh limit';

    my $catches = sub {
        my $done = eval { 1 while 1; 1 };
        die $@ if !$done && Bounded::stopped($@);
        return 'caught';
    };
    is bounded( 0.2, $catches ), [0], 'code that catches its own errors passes the stop on';
    ok !Bounded::stopped("broken input\n"), 'and no other error reads as the stop';
};

subtest 'a death passes through the bound' => sub {
    like dies {
        bounded( 5, sub { die "broken input\n" } )
    }, qr/\Abroken input\n\z/, 'the caller reads the reason';
    my $rang = 0;
    local $SIG{ALRM} = sub { $rang = 1 };
    eval {
        bounded( 0.3, sub { die "early\n" } );
        1;
    } or Time::HiRes::sleep(1.2);
    is $rang, 0, 'and no alarm is left behind';
};

subtest 'code under the bound that ends the process gives its values and its death' => sub {
    is [ Bounded::or_exit( 5, 'the code', sub { return ( 2, 3 ) } ) ], [ 2, 3 ],
      'a list reaches a caller that asks for one';
    is scalar Bounded::or_exit( 5, 'the code', sub { return wantarray ? 'list' : 'value' } ), 'value',
      'and the code sees the context of its caller';
    like dies {
        Bounded::or_exit( 5, 'the code', sub { die "broken input\n" } )
    }, qr/\Abroken input\n\z/, 'the caller reads the reason of a death';

    my $rang = 0;
    local $SIG{ALRM} = sub { $rang++ };
    eval {
        Bounded::or_exit( 0.3, 'the code', sub { die "early\n" } );
        1;
    } or Time::HiRes::sleep(0.6);
    is $rang, 0, 'and no alarm is left behind';

    Capability::has( 'posix-processes', $^O ne 'MSWin32', 'only a POSIX alarm reports the time that it had left' )
      or return;
    alarm 1;
    is Bounded::or_exit( 5, 'the code', sub { return 'inside' } ), 'inside', 'code runs under a bound inside an alarm';
    Time::HiRes::sleep(1.5) if !$rang;
    is $rang, 1, 'and the alarm of the caller rings when the bound has ended';
};

sub sum_of (@numbers) {
    my $sum = 0;
    $sum += $_ for @numbers;
    return wantarray ? ( $sum, scalar @numbers ) : $sum;
}

subtest 'every call of a sub runs under the bound' => sub {
    Bounded::each_call( \*sum_of, 5 );
    is [ sum_of( 2, 3 ) ],       [ 5, 2 ], 'a call gives its list';
    is scalar sum_of( 2, 3, 4 ), 9,        'and its value in the context of its caller';
    like dies { Bounded::each_call( \*STDIN, 5 ) }, qr/\Athe glob holds no sub$/, 'a glob without a sub is refused';
};

# The held code catches every error, as a pool that starts a command again does.
# A stop that dies would end inside that code, so the process ends only when the stop leaves it.
subtest 'code that catches every error ends with its process' => sub {
    Capability::has( 'posix-processes', $^O ne 'MSWin32', 'the case waits on a pipe for a process that a signal ends' )
      or return;
    my $directory = File::Temp::tempdir( CLEANUP => 1 );
    my $script    = "$directory/held.pl";
    open my $source, '>', $script or die "open $script: $!";
    print {$source} <<'PERL' or die "write $script: $!";
use v5.36;
use lib 't/lib';
use Bounded;
open STDERR, '>&', \*STDOUT or die "join the streams: $!";

sub held () {
    eval { select undef, undef, undef, 0.01; 1 } while 1;
    return;
}
Bounded::each_call( \*held, 0.3 );
held();
print "returned\n";
PERL
    close $source or die "close $script: $!";
    my $pid = open my $held, q{-|}, $^X, $script or die "run $script: $!";
    kill 'KILL', $pid if !IO::Select->new($held)->can_read(5);
    my $output = do { local $/ = undef; readline $held };
    close $held and die "the held code ended with success\n";
    is [ $? >> 8, $? & 127, $output ], [ 1, 0, "a call of main::held did not return within 0.3 s\n" ],
      'the bound ends the process with a failing status and names the code';
};

Gate::checked( 'bounded runs', $runs, at_least => 7 );

done_testing;
