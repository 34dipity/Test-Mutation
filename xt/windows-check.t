use v5.36;
use Test2::V0;
use Cwd            ();
use Digest::SHA    ();
use File::Basename qw(basename dirname);
use Time::HiRes    ();
use lib 't/lib', 't/e2e/lib', 'xt/lib';
use BoundedCommandCapture qw(capture_command);
use PhysicalPath;
use Fixture qw(write_file);
use Gate;
use Library                ();
use TaskGraph              ();
use Test::Mutation::Source ();
use WindowsCheck           ();

subtest 'the native check tests the installed driver and installs the archive' => sub {
    my @steps = WindowsCheck::steps( map { $_ => "<$_>" } qw(archive make modules perl prefix quoted temporary) );
    my @tests = WindowsCheck::tests();
    is [ map { join q{ }, $_->@[ 1 .. $#$_ ] } @steps ],
      [
        '<perl> -S carton install --deployment --without develop --path <modules>',
        '<perl> Makefile.PL INSTALL_BASE=<prefix>',
        '<make> install',
        "<make> test TEST_FILES=@tests",
        '<perl> xt/bin/check-installed-driver <prefix>',
        '<perl> -S prove -lv xt/install',
      ],
      'the order of the commands';
    for my $name (qw(TEMP TMP TMPDIR)) {
        is [ map { $_->[0]{$name} } @steps ], [ ('<temporary>') x 3, ('<quoted>') x 2, '<temporary>' ],
          "the tests take a quoted temporary directory from $name";
    }
    is [ map { $_->[0]{PERL5LIB} } @steps ], [ undef, ('<modules>/lib/perl5') x 4, undef ],
      'the archive finds no locked dependency of the checkout';
    is [ map { $_->[0]{HARNESS_OPTIONS} } @steps ], [ (undef) x 3, 'j4', undef, undef ], 'four tests run at a time';
    is $steps[-1][0]{TEST_MUTATION_DISTRIBUTION},   '<archive>', 'the last command installs the received archive';
    my ( $locked, $changed ) = map { WindowsCheck::modules( '<data>', $_ ) } qw(cpanfile.snapshot cpanfile);
    like $locked, qr{\A<data>/test-mutation/modules-[0-9a-f]{12}\z}, 'the modules stay outside the checkout';
    is WindowsCheck::modules( '<data>', 'cpanfile.snapshot' ), $locked, 'the next check finds the same modules';
    isnt $changed,                                             $locked, 'another snapshot gets its own modules';
};

subtest 'the checks after the installation run at the same time' => sub {
    my ( $stages, $run ) = grep { $_ } map { WindowsCheck->can($_) } qw(stages run_together);
    ok defined $run, 'the native check runs its steps in stages' or return;
    is [ map { scalar @$_ } $stages->( temporary => '<temporary>' ) ], [ 1, 1, 1, 3 ],
      'the tests, the installed driver, and the archive share the last stage';

    my $directory = PhysicalPath::temporary();
    my $program   = write_file( "$directory/meet.pl", <<'PERL' );
open my $own, '>', $ENV{OWN} or die $!;
close $own or die $!;
for ( 1 .. 400 ) { last if -e $ENV{OTHER}; select undef, undef, undef, 0.05 }
exit( -e $ENV{OTHER} ? shift : 99 );
PERL
    my $meeting = sub ( $name, @status ) {
        my @file = map { "$directory/$name-$_" } 0, 1;
        return map { [ { OWN => $file[$_], OTHER => $file[ 1 - $_ ] }, $^X, $program, $status[$_] ] } 0, 1;
    };
    ok lives { $run->( $meeting->( 'passed', 0, 0 ) ) }, 'each step starts before the other one ends';
    is dies { $run->( $meeting->( 'failed', 3, 4 ) ) },
      join( q{}, map { "exit status $_ from $^X $program $_\n" } 3, 4 ),
      'a failed stage names each failed command';
    ok !exists $ENV{OWN}, 'a step keeps its environment to itself';
};

sub checked_process ( $shared, $program ) {
    my ($switches) = map { $_->[0]{HARNESS_PERL_SWITCHES} // () } WindowsCheck::steps( temporary => $shared );
    return capture_command(
        command      => [ $^X, split( q{ }, $switches ), '-e', $program ],
        cwd          => Cwd::getcwd(),
        environment  => { %ENV, HARNESS_PERL_SWITCHES => $switches, map { $_ => $shared } qw(TEMP TMP TMPDIR) },
        output_limit => 4096,
        timeout      => 30,
    );
}

subtest 'a temporary directory that stays behind fails its test' => sub {
    my $ended = checked_process( PhysicalPath::temporary(), '*File::Temp::rmtree = sub { warn "$_[0] stays\n" }' );
    like $ended->{stderr}, qr/ stays$/m, 'the cleanup at the end of the process warns';
    is $ended->{exit}, 255, 'the warning counts as an uncaptured one';
};

subtest 'tests that draw the same temporary name keep separate directories' => sub {
    my $shared     = PhysicalPath::temporary();
    my ($switches) = map { $_->[0]{HARNESS_PERL_SWITCHES} // () } WindowsCheck::steps( temporary => $shared );
    my $program    = <<'PERL';
srand 1;
print File::Temp::tempdir( CLEANUP => 1 ), "\n", $ENV{HARNESS_PERL_SWITCHES} // 'no switches';
PERL
    my %test = (
        command      => [ $^X, split( q{ }, $switches ), '-e', $program ],
        cwd          => Cwd::getcwd(),
        environment  => { %ENV, HARNESS_PERL_SWITCHES => $switches, map { $_ => $shared } qw(TEMP TMP TMPDIR) },
        output_limit => 4096,
        timeout      => 30,
    );
    my @printed = map { [ split /\n/, capture_command(%test)->{stdout} ] } 1 .. 2;
    my @made    = map { $_->[0] } @printed;
    is basename( $made[0] ),  basename( $made[1] ), 'one seed gives both test processes the same name';
    isnt dirname( $made[0] ), dirname( $made[1] ),  'each process draws the name in its own directory';
    is [ map { dirname( dirname($_) ) } @made ], [ ($shared) x 2 ],
      'both directories are inside the temporary directory of the check';
    is [ map { $_->[1] } @printed ], [ ('no switches') x 2 ], 'a harness that a test starts loads none of the modules';
    is [ glob "$shared/*" ],         [],                      'each directory disappears with its process';
};

subtest 'the native check rejects other bytes and installs the ones that it verified' => sub {
    my $directory = PhysicalPath::temporary();
    my $archive   = write_file( "$directory/sent/Test-Mutation-0.001.tar.gz", 'candidate' );
    my $digest    = Digest::SHA::sha256_hex('candidate');
    my $refused   = dies { WindowsCheck::received( $archive, Digest::SHA::sha256_hex('another'), $directory ) };
    is $refused, "the received archive has the SHA-256 $digest\n", 'an archive with another digest stops the check';
    my $kept = WindowsCheck::received( $archive, $digest, $directory );
    write_file( $archive, 'another' );
    is Test::Mutation::Source::read_bytes($kept), 'candidate', 'a later transfer leaves the kept archive alone';
};

subtest 'every native test belongs to the Windows check' => sub {
    my @tests = Library::tests('t')->@*;
    my @native =
      grep { Test::Mutation::Source::read_bytes($_) =~ /Capability::(?:need|has)\(\s*'windows-native'/ } @tests;
    my %listed;
    for my $name ( WindowsCheck::tests() ) {
        my $pattern = quotemeta($name) =~ s{\\[*]}{[^/]*}gr;
        my @matched = grep { /\A$pattern\z/ } @tests;
        ok scalar @matched, "$name names an existing test";
        $listed{$_} = 1 for @matched;
    }
    is [ grep { !$listed{$_} } @native ], [], 'a test for Windows alone runs there';
    my ($quick) = Test::Mutation::Source::read_bytes('Makefile.PL') =~ /^my \@tests = \((.*?)\$ENV/m;
    my @installed = $quick =~ /'([^']+)'/g;
    is [ ( WindowsCheck::tests() )[ 0 .. $#installed ] ], \@installed, 'every test of an installation runs there';
    ok $listed{'t/e2e/memory-limit.t'},        'a run there limits the memory of its tests through the job';
    ok $listed{'t/e2e/names-outside-ascii.t'}, 'a run there opens files with names outside ASCII';
    ok $listed{'t/e2e/run-events.t'},          'a run there writes its events';
    Gate::checked( 'native Windows tests',             scalar @native,      at_least => 6 );
    Gate::checked( 'test patterns of an installation', scalar @installed,   at_least => 3 );
    Gate::checked( 'tests of the Windows check',       scalar keys %listed, at_least => 240 );
};

my $scratch = PhysicalPath::temporary();
my $project = "$scratch/project";
my $check   = Cwd::abs_path('xt/bin/check-on-windows');
my %file    = (
    'Makefile.PL' => <<'PERL',
open my $makefile, '>', 'Makefile' or die $!;
print {$makefile} "dist:\n\t\@cp source Test-Mutation-0.001.tar.gz\n";
close $makefile or die $!;
PERL
    'xt/bin/distribution-manifest' => "exit 0;\n",
    '.gitignore'                   => "/Makefile\n/Test-Mutation-*.tar.gz\n",
    source                         => "committed\n",
);
write_file( "$project/$_", $file{$_} ) for keys %file;
local $ENV{GIT_CONFIG_GLOBAL} = '/dev/null';
my @author = qw(-c user.name=Fixture -c user.email=check@example.invalid);
for my $command ( [qw(init --quiet)], [qw(add --all)], [ @author, qw(commit --quiet -m Candidate) ] ) {
    system( 'git', '-C', $project, @$command ) == 0 or die "prepare the test repository\n";
}
write_file( "$project/source", "edited\n" );
write_file( "$project/draft",  "untracked\n" );
my $remote = write_file( "$scratch/remote command", <<'SH' );
#!/bin/sh
set -eu
trap 'echo stopped >> "$CHECK_LOG"; exit 143' TERM
{
    pwd
    printf '%s\n' "$@"
    git ls-files --cached --others --exclude-standard | LC_ALL=C sort
    cat source
} > "$CHECK_LOG"
while [ -n "${CHECK_WAIT:-}" ]; do sleep 0.1; done
exit "${CHECK_EXIT:-0}"
SH
chmod oct '755', $remote or die "make the remote command executable: $!";
local $ENV{CHECK_LOG} = "$scratch/log";

sub launched () {
    unlink $ENV{CHECK_LOG};
    my $program = 'cd "$1" && exec "$2" "$3" > "$4" 2>&1';
    my $status  = system 'sh', '-c', $program, 'check', $project, $^X, $check, "$scratch/output";
    my @log     = -e $ENV{CHECK_LOG} ? split /\n/, Test::Mutation::Source::read_bytes( $ENV{CHECK_LOG} ) : ();
    return ( $status >> 8, Test::Mutation::Source::read_bytes("$scratch/output"), @log );
}

subtest 'the launcher sends the candidate commit and its archive' => sub {
    local $ENV{TEST_MUTATION_WINDOWS_COMMAND} = "'$remote' machine --";
    my ( $status, $output, $directory, @log ) = launched();
    is $status, 0, 'a successful remote check passes' or diag $output;
    my $archive = 'distribution/Test-Mutation-0.001.tar.gz';
    my @native  = ( qw(perl xt/bin/check-native-windows), $archive, Digest::SHA::sha256_hex("committed\n") );
    is \@log, [ 'machine', '--', @native, sort( keys %file, $archive ), 'committed' ],
      'the remote command receives the committed files, the archive, and its digest';
    ok !-e $directory, 'the copy is removed after the check';
};

subtest 'the launcher rejects a failed remote check' => sub {
    local $ENV{TEST_MUTATION_WINDOWS_COMMAND} = "'$remote' machine --";
    local $ENV{CHECK_EXIT}                    = 7;
    my ( $status, $output, $directory ) = launched();
    isnt $status, 0, 'a failed remote check fails the launcher';
    unlike $output, qr/passed/, 'the output claims no success';
    ok !-e $directory, 'the copy is removed after the failure';
};

subtest 'the launcher needs a command' => sub {
    is TaskGraph::tasks()->{'check-on-windows'}{run}, 'perl xt/bin/check-on-windows', 'one task starts the launcher';
    for my $unset ( undef, q{ } ) {
        local $ENV{TEST_MUTATION_WINDOWS_COMMAND} = $unset;
        delete local $ENV{TEST_MUTATION_WINDOWS_COMMAND} if !defined $unset;
        my ( $status, $output, @log ) = launched();
        isnt $status, 0, 'a check without a machine fails';
        like $output,
          qr/\ATEST_MUTATION_WINDOWS_COMMAND must name a command that .* to a new directory on a Windows machine/,
          'the message names the variable and the task of the command';
        is \@log, [], 'nothing ran';
    }
};

subtest 'a stopped launcher stops the remote command' => sub {
    local $ENV{TEST_MUTATION_WINDOWS_COMMAND} = "'$remote' machine --";
    local $ENV{CHECK_WAIT}                    = 1;
    unlink $ENV{CHECK_LOG};
    my $logged = sub ($word) {
        for ( 1 .. 200 ) {
            return 1 if -e $ENV{CHECK_LOG} && Test::Mutation::Source::read_bytes( $ENV{CHECK_LOG} ) =~ /^$word$/m;
            Time::HiRes::sleep(0.05);
        }
        return 0;
    };
    my $pid = fork // die "start the launcher: $!";
    if ( !$pid ) {
        chdir $project or die "enter the project: $!";
        open STDOUT, '>',  "$scratch/output" or die "open the output: $!";
        open STDERR, '>&', \*STDOUT          or die "join the error output: $!";
        exec $^X, $check or die "start the launcher: $!";
    }
    ok $logged->('committed'), 'the remote command runs';
    kill TERM => $pid;
    waitpid $pid, 0;
    isnt $?, 0, 'the stopped launcher fails';
    ok $logged->('stopped'), 'the remote command receives the signal';
    my ($directory) = split /\n/, Test::Mutation::Source::read_bytes( $ENV{CHECK_LOG} );
    ok !-e $directory, 'the copy is removed after the signal';
};

done_testing;
