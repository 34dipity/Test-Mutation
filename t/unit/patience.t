use v5.36;
use Test2::V0;
use File::Temp  ();
use IO::Select  ();
use Socket      ();
use Time::HiRes ();
use lib 't/lib';
use ManualClock;
use Patience;
use Test::Mutation::Settings;

# A measurement ends a test at its time limit, and only a test that fails before the limit detects a mutant.
my $floor = Test::Mutation::Settings::of_call( { root => q{.} } )->timeout_floor;
ok Patience::seconds() > 0 && Patience::seconds() * 2 <= $floor,
  'a wait for a withheld event ends within half of the smallest time limit of a measurement';

subtest 'a wait that no event ends fails its test' => sub {
    socketpair my $near, my $far, Socket::AF_UNIX(), Socket::SOCK_STREAM(), 0 or die "create a channel: $!";
    my $select = IO::Select->new($near);
    my $clock  = ManualClock->new( patience => 0.05 );
    like dies { $clock->wait_for( $select, 1 ) }, qr/\Athe pool waited 0\.05 seconds for an event that did not come$/,
      'a silent channel ends the wait with the cause';
    syswrite $far, 'S' or die "write to the channel: $!";
    is $clock->wait_for( $select, 1 ), [$near],  'an event ends a wait of the same clock';
    is $clock->asked,                  [ 1, 1 ], 'both waits count';
};

subtest 'a step that waits for a test process gives up with the patience' => sub {
    my $directory = File::Temp::tempdir( CLEANUP => 1 );
    my $taken     = 0;
    my $step      = ManualClock::after_ready( "$directory/ready", sub (@) { return ++$taken }, 0.05 );
    like dies { $step->() }, qr/\Ano test process wrote \Q$directory\E\/ready$/, 'a missing mark ends the step';
    is $taken, 0, 'the step never ran';
    open my $mark, '>', "$directory/ready" or die "open the mark: $!";
    print {$mark} 'ready' or die "write the mark: $!";
    close $mark           or die "close the mark: $!";
    is $step->(), 1, 'the step runs once the mark has content';
};

# The wait that runs out below spends the patience of this process, so no later case of this file may wait.
subtest 'a file waits once at most for a state that a broken pool never reaches' => sub {
    my $looks = 0;
    ok Patience::reached( sub { return ++$looks >= 3 } ), 'the wait ends once the state holds';
    is $looks, 3, 'at the third look';

    my $started = Time::HiRes::time();
    ok !Patience::reached( sub { return 0 }, 0.2 ), 'a state that never holds ends the wait';
    my $waited = Time::HiRes::time() - $started;
    ok $waited >= 0.2 && $waited < Patience::seconds(), 'after the patience of the wait, and no later';

    $looks = 0;
    ok !Patience::reached( sub { return ++$looks >= 2 } ), 'a later wait of the file gives up';
    is $looks, 1, 'after one look';
    ok Patience::reached( sub { return 1 } ), 'and a state that holds at that look still counts';
};

done_testing;
