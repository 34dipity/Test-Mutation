use v5.36;
use Test2::V0;
use lib 't/lib', 'xt/lib';
use Gate;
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

my $wrapper = qr{\Ash xt/bin/(?:run-in-private-container|check-capture-isolation) };

sub starting_prove (@tasks) {
    my $direct = sub ($task) {
        return scalar grep { /\bprove\b/ && !/$wrapper/ } $task->{commands}->@*;
    };
    return grep { $direct->($_) } @tasks;
}

sub unchecked (@tasks) {
    return [ map { $_->{name} } grep { ( $_->{env}{HARNESS_PERL_SWITCHES} // q{} ) ne $SWITCHES } @tasks ];
}

subtest 'the scan rejects a task that starts prove without the warning check' => sub {
    my $refused = sub ( $command, @switches ) {
        my %env   = map { ( HARNESS_PERL_SWITCHES => $_ ) } @switches;
        my %tasks = ( sample => { run => $command, env => \%env } );
        return unchecked( starting_prove( TaskGraph::reached( \%tasks, 'sample' ) ) );
    };
    is $refused->( 'prove -l t/unit', $SWITCHES ),          [],         'a task with every switch';
    is $refused->('prove -l t/unit'),                       ['sample'], 'a task without a switch';
    is $refused->( 'prove -l t/unit', '-MNoLostWrappers' ), ['sample'], 'a task that lacks one of the switches';
    my $contained = $refused->('sh xt/bin/run-in-private-container prove -l t/unit');
    is $contained, [], 'the private container passes the switches itself';
};

subtest 'every task that starts prove itself loads the warning check' => sub {
    my $tasks    = TaskGraph::tasks();
    my @reached  = map { TaskGraph::reached( $tasks, $_ ) } qw(check-ci check-hosted);
    my @starting = starting_prove(@reached);
    Gate::findings( 'warning-check', unchecked(@starting) );
    Gate::checked( 'tasks that start prove', scalar @starting, at_least => 3 );
    my %reached = map { $_->{name} => 1 } @reached;
    ok $reached{$_}, "the checks reach $_" for qw(test-release-tools check-interpreters e2e check-hosted);
};

done_testing;
