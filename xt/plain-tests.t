use v5.36;
use Test2::V0;
use File::Path ();
use File::Temp ();
use POSIX      ();
use lib 't/lib', 'xt/lib';
use Gate;
use PlainTests;
use VerdictCheck;
use Workers;

my %FILE = (
    'lib/Calc.pm' => <<'PERL',
package Calc;
use strict;
use warnings;
sub sum { return $_[0] + $_[1] }
sub twice { return 2 * $_[0] }
sub unused { return 1 }
1;
PERL
    't/sum.t' => <<'PERL',
use strict;
use warnings;
use Test::More tests => 1;
use Calc;
is Calc::sum( 2, 3 ), 5, 'the sum';
PERL
    't/twice.t' => <<'PERL',
use strict;
use warnings;
use Test::More tests => 1;
use Calc;
is Calc::twice(2), 4, 'twice the number';
PERL
    't/trace.t' => <<'PERL',
use strict;
use warnings;
use Test::More tests => 1;
ok !-e 'trace', 'no earlier run left a trace';
open my $trace, '>', 'trace' or die "write trace: $!";
close $trace or die "close trace: $!";
PERL
);

sub project (%more) {
    my $root = File::Temp->newdir;
    my %text = ( %FILE, %more );
    for my $path ( sort keys %text ) {
        my ($directory) = $path =~ m{\A(.*)/};
        File::Path::make_path("$root/tree/$directory");
        open my $handle, '>', "$root/tree/$path" or die "write $path: $!";
        print {$handle} $text{$path} or die "write $path: $!";
        close $handle                or die "close $path: $!";
        chmod oct '444', "$root/tree/$path" or die "chmod $path: $!";
    }
    return $root;
}

sub mutant ( $id, $status, $line, $original, $replacement, %more ) {
    my $column = 1 + index( ( split /^/, $FILE{'lib/Calc.pm'} )[ $line - 1 ], $original );
    return {
        id          => $id,
        status      => $status,
        file        => 'lib/Calc.pm',
        line        => $line,
        column      => $column,
        original    => $original,
        replacement => $replacement,
        %more
    };
}

sub verdicts ( $root, @mutants ) {
    return PlainTests::verdicts(
        tree          => "$root/tree",
        command       => [qw(prove -lr t)],
        place         => "$root/place",
        jobs          => 3,
        spare_seconds => 2,
        mutants       => \@mutants
    );
}

subtest 'the workers keep the order of their items and pass a failure on' => sub {
    my $twice = sub ( $item, $worker ) { 2 * $item };
    my $full  = sub ( $item, $worker ) { $item == 2 ? die "no room for $item\n" : $item };
    my $gone  = sub ( $item, $worker ) { POSIX::_exit(0) };
    is Workers::results( [ 1 .. 7 ], 3, $twice ), [ map { 2 * $_ } 1 .. 7 ], 'a result stands at the place of its item';
    is Workers::results( [],         3, $twice ), [],                        'no item needs a worker';
    like dies { Workers::results( [ 1 .. 3 ], 3, $full ) }, qr/\Ano room for 2\n/, 'the failure of one worker ends all';
    like dies { Workers::results( [1], 3, $gone ) }, qr/\Aa worker ended without its results\n/,
      'so does a lost worker';
};

subtest 'the tests of a project answer for each mutant in a fresh copy' => sub {
    my $root    = project();
    my @mutants = (
        mutant( 'killed',   'Killed',       4, q{+},                   q{-}, killed_by => 't/sum.t' ),
        mutant( 'survived', 'Survived',     5, q{*},                   q{+} ),
        mutant( 'unused',   'NoCoverage',   6, 'return 1',             'return 0' ),
        mutant( 'endless',  'Timeout',      4, 'return $_[0] + $_[1]', '1 while 1' ),
        mutant( 'refused',  'CompileError', 5, 'return 2',             'return 2 2' ),
    );
    my $verdicts = verdicts( $root, @mutants );
    is VerdictCheck::disputes( \@mutants, $verdicts ), [], 'the answers agree with each verdict';
    is [ sort keys $verdicts->{answers}->%* ], [qw(endless killed survived unused)],
      'a mutant that perl refuses gets no question';
    is [ map { $_->{files} } $verdicts->{controls}->@{ 'every test', 't/sum.t' } ], [ 3, 1 ],
      'the same tests run without a mutant first';
    is $verdicts->{answers}{killed}{failing}, ['t/sum.t'], 'an answer names the test that fails';
    is [ map { -e "$root/$_" ? $_ : () } 'tree/trace', map { "place/$_" } 0 .. 2 ], [],
      'the project keeps its files, and no copy stays';
};

subtest 'an answer tells a failure before the limit from a test that runs on' => sub {
    my $waits = '1 while Calc::sum( 2, 3 ) != 5;';
    my $asks  = 'is Calc::sum( 2, 3 ), 5, q{the sum};';
    my %body  = (
        't/reported.t' => "$asks $waits",
        't/inner.t'    => "subtest inner => sub { $asks $waits };",
        't/later.t'    => "TODO: { local \$TODO = 'later'; $asks } $waits",
        't/silent.t'   => "$waits $asks",
    );
    my $root    = project( map { $_ => "use strict; use Test::More; use Calc; $body{$_} done_testing;" } keys %body );
    my @mutants = map { mutant( $_, 'Killed', 4, q{+}, q{-}, killed_by => $_ ) } sort keys %body;
    my $answers = verdicts( $root, @mutants )->{answers};
    is [ map { $_->{limit} } $answers->@{ sort keys %body } ], [ 1, 1, 1, 1 ],   'each test runs past the limit';
    is [ grep { $answers->{$_}{reported} } sort keys %body ],  ['t/reported.t'], 'and one of them failed first';
};

subtest 'a project is built with the mutant in its source' => sub {
    my $root  = project();
    my @built = ( [qw(mkdir blib)], [qw(cp -R lib blib/lib)] );
    my %ask   = ( tree => "$root/tree", command => [qw(prove -br t)], place => "$root/place", jobs => 2 );
    my $plus  = mutant( 'killed', 'Killed', 4, q{+}, q{-}, killed_by => 't/sum.t' );
    my $asked = PlainTests::verdicts( %ask, build => \@built, mutants => [$plus] );
    is VerdictCheck::disputes( [$plus], $asked ), [], 'the tests of the built files find the mutant';
    my $failed = PlainTests::verdicts( %ask, build => [ @built, [qw(mkdir blib)] ], mutants => [$plus] );
    is [ $failed->{controls}{'t/sum.t'}->@{qw(limit files)} ], [ 0, undef ], 'a build that fails runs no test';
    is [ map { $_->{kind} } VerdictCheck::disputes( [$plus], $failed )->@* ],
      ['a test that answers for a mutant fails without it'], 'and its tests answer nothing';
};

subtest 'the tests of a project reject a false verdict' => sub {
    my $root    = project();
    my @mutants = (
        mutant( 'false-kill',    'Killed',     5, q{*},                   q{+}, killed_by => 't/twice.t' ),
        mutant( 'missed-kill',   'Survived',   4, q{+},                   q{-} ),
        mutant( 'missed-unused', 'NoCoverage', 4, q{+},                   q{-} ),
        mutant( 'false-timeout', 'Timeout',    5, q{*},                   q{+} ),
        mutant( 'endless',       'Survived',   4, 'return $_[0] + $_[1]', '1 while 1' ),
        { mutant( 'elsewhere', 'Survived', 5, q{*}, q{+} )->%*, line => 4 },
        mutant( 'without-a-test', 'Killed', 4, q{+}, q{-}, killed_by => 't/none.t' ),
    );
    my $disputes = VerdictCheck::disputes( \@mutants, verdicts( $root, @mutants ) );
    my %kind     = map { $_->{mutant}{id} => $_->{kind} } $disputes->@*;
    is \%kind,
      {
        'false-kill'     => 'the test that killed a mutant passes with it',
        'missed-kill'    => 'a test fails with a mutant that no test detected',
        'missed-unused'  => 'a test fails with a mutant that no test detected',
        'false-timeout'  => 'every test passes with a mutant that timed out',
        'endless'        => 'the tests give no answer about a mutant',
        'elsewhere'      => 'the file holds other code at the place of a mutant',
        'without-a-test' => 'a test that answers for a mutant fails without it',
      },
      'each false verdict gets its contradiction';
    Gate::checked( 'false verdicts that the tests refuse', scalar keys %kind, at_least => 7 );
};

done_testing;
