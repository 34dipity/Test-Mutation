use v5.36;
use Test2::V0;
use File::Temp  ();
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

sub counted (@numbers) {
    return scalar @numbers;
}

# A signature check that compiles at the first call puts the compiled sub into the glob, as the late sub does here.
sub late (@numbers) {
    no warnings 'redefine';
    *late = \&counted;
    return counted(@numbers);
}

subtest 'every call of a sub runs under the bound' => sub {
    my $bounded = Bounded::each_call( \*sum_of, 5 );
    is [ sum_of( 2, 3 ) ],       [ 5, 2 ], 'a call gives its list';
    is scalar sum_of( 2, 3, 4 ), 9,        'and its value in the context of its caller';
    ref_is \&sum_of, $bounded, 'the glob holds the bounded sub';
    like dies { Bounded::each_call( \*STDIN, 5 ) }, qr/\Athe glob holds no sub$/, 'a glob without a sub is refused';

    my $late = Bounded::each_call( \*late, 5 );
    is late( 2, 3 ), 2, 'a sub that puts another one into its glob gives the value of the other';
    is late( 2, 3, 4 ), 3, 'and so does a later call';
    ref_is \&late, $late, 'while the glob holds the bounded sub again after each call';
};

# The held code catches every error, as a pool that starts a command again does.
# A stop that dies would end inside that code, so the process ends only when the stop leaves it.
# The held sub puts the waiting one into its glob at the first call, and the second call still meets the bound.
subtest 'code that catches every error ends with its process at any call' => sub {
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
$| = 1;
my $calls = 0;

sub waits () {
    return if !$calls++;
    eval { select undef, undef, undef, 0.01; 1 } while 1;
    return;
}

sub held () {
    no warnings 'redefine';
    *held = \&waits;
    return waits();
}
Bounded::each_call( \*held, 0.3 );
held();
print "the first call returned\n";
held();
print "the second call returned\n";
PERL
    close $source or die "close $script: $!";
    my $pid = open my $held, q{-|}, $^X, $script or die "run $script: $!";
    my ( $ended, $output ) = Bounded::ended( 5, sub { local $/ = undef; return scalar readline $held } );
    kill 'KILL', $pid if !$ended;
    close $held and die "the held code ended with success\n";
    is [ $? >> 8, $? & 127, $output ],
      [ 1, 0, "the first call returned\na call of main::held did not return within 0.3 s\n" ],
      'the bound ends the process with a failing status and names the code';
};

Gate::checked( 'bounded runs', $runs, at_least => 7 );

done_testing;
