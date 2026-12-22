use v5.36;
use Test2::V0;
use lib 'xt/lib';
use TaskGraph              ();
use Test::Mutation::Source ();

my $SWITCHES = '-Mlib=t/lib -MNoUncapturedWarnings -MNoVanishedSharedTemporaries -MNoLostWrappers';
my %passed   = (
    'xt/bin/run-in-private-container' => qr/--env "HARNESS_PERL_SWITCHES=\Q$SWITCHES\E"/,
    'xt/bin/check-capture-isolation'  => qr/--env "HARNESS_PERL_SWITCHES=\Q$SWITCHES\E"/,
    'xt/bin/check-interpreters'       => qr/'--env',\s+'HARNESS_PERL_SWITCHES=\Q$SWITCHES\E'/,
    'xt/lib/WindowsCheck.pm'          => qr/^my \$SWITCHES\s+= '\Q$SWITCHES\E';$/m,
);
like Test::Mutation::Source::read_bytes($_), $passed{$_}, "$_ passes the warning check to its test files"
  for sort keys %passed;

subtest 'every task that starts prove itself loads the warning check' => sub {
    my $tasks   = TaskGraph::tasks();
    my @reached = map { TaskGraph::reached( $tasks, $_ ) } qw(check-ci check-hosted);
    my $wrapped = qr{\Ash xt/bin/(?:run-in-private-container|check-capture-isolation) };
    for my $task (@reached) {
        next if !grep { /\bprove\b/ && !/$wrapped/ } $task->{commands}->@*;
        is $task->{env}{HARNESS_PERL_SWITCHES}, $SWITCHES, "the $task->{name} task loads the warning check";
    }
    my %reached = map { $_->{name} => 1 } @reached;
    ok $reached{$_}, "the checks reach $_" for qw(test-release-tools check-interpreters e2e check-hosted);
};

done_testing;
