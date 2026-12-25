use v5.36;
use Test2::V0;
use Cwd        ();
use File::Path ();
use File::Temp ();
use IPC::Open3 ();
use POSIX      ();
use lib 't/lib';
use Gate;

my $tools   = Cwd::abs_path('xt/lib');
my $counted = 0;

sub write_file ( $path, $text ) {
    open my $handle, '>', $path or die "write $path: $!";
    print {$handle} $text or die "write $path: $!";
    close $handle         or die "close $path: $!";
    return;
}

sub runs_from ( $directory, $ending = 'exec' ) {
    my $scratch = File::Temp::tempdir( CLEANUP => 1 );
    File::Path::make_path( "$scratch/$directory", "$scratch/lib" );
    write_file( "$scratch/lib/Spawn.pm", <<'PERL' );
package Spawn;
use v5.36;
use POSIX ();

sub run ($ending) {
    my $pid = fork;
    die "fork: $!" unless defined $pid;
    if ( !$pid ) {
        exit 0 if $ending eq 'exit';
        exec { $^X } $^X, '-e', '1' or POSIX::_exit(127);
    }
    waitpid $pid, 0;
    return $?;
}

1;
PERL
    write_file( "$scratch/$directory/spawn.t", "use lib 'lib';\nuse Spawn;\nexit( Spawn::run('$ending') ? 1 : 0 );\n" );
    local $ENV{DEVEL_COVER_OPTIONS} = "-db,$scratch/cover_db,-silent,1,-ignore,.,+select,(?:^|/)lib/Spawn[.]pm\$";
    my $pid = fork;
    die "fork: $!" unless defined $pid;
    if ( !$pid ) {
        chdir $scratch or POSIX::_exit(126);
        exec {$^X} $^X, '-MDevel::Cover', "-I$tools", '-MCoverageAtExit=t/unit/spawn.t', "$directory/spawn.t"
          or POSIX::_exit(127);
    }
    waitpid $pid, 0;
    is $?, 0, "the test under $directory ran its child";
    opendir my $runs, "$scratch/cover_db/runs" or die "read the coverage runs: $!";
    my @names = grep { !/\A[.]/ } readdir $runs;
    closedir $runs or die "close the coverage runs: $!";
    $counted += @names;
    return scalar @names;
}

subtest 'the helper rejects a process that runs without Devel::Cover' => sub {
    my $pid = IPC::Open3::open3( my $input, my $output, undef, $^X, "-I$tools", '-MCoverageAtExit', '-e', '1' );
    close $input or die "close the input of the child: $!";
    my $message = do { local $/ = undef; <$output> };
    waitpid( $pid, 0 ) == $pid or die "wait for the child: $!";
    isnt $?, 0, 'the process fails before its program';
    like $message, qr/^load Devel::Cover before CoverageAtExit$/m, 'the failure names the missing instrumentation';
};

subtest 'a forked child writes its run before an exec only in a named test' => sub {
    is runs_from('t/unit'), 2, 'a forked child of the named test writes its run before its exec';
    is runs_from('t/e2e'),  1, 'a forked child of another test writes no run before its exec';
};

subtest 'a forked child that exits writes its run outside the named test' => sub {
    is runs_from( 't/e2e', 'exit' ), 2, 'a forked child of another test keeps the run of its own exit';
};

subtest 'the coverage stage names a test that exists' => sub {
    open my $stage, '<', 'xt/bin/measure-coverage' or die "read the coverage stage: $!";
    my $source = do { local $/ = undef; <$stage> };
    close $stage or die "close the coverage stage: $!";
    my ($named) = $source =~ /-MCoverageAtExit=([^\s']+)/;
    ok defined $named && -f $named, 'a renamed test cannot drop the lines before an exec unnoticed', $named;
};

subtest 'a process that the test starts keeps Devel::Cover without the module' => sub {
    my $scratch = File::Temp::tempdir( CLEANUP => 1 );
    local $ENV{HARNESS_PERL_SWITCHES} = "-MDevel::Cover -Mlib=$tools -MCoverageAtExit=t/unit/spawn.t";
    local $ENV{DEVEL_COVER_OPTIONS}   = "-db,$scratch/cover_db,-silent,1";
    open my $child, '-|', $^X, '-MDevel::Cover', "-Mlib=$tools", '-MCoverageAtExit=t/unit/spawn.t', '-e',
      'print $ENV{HARNESS_PERL_SWITCHES}'
      or die "start the child: $!";
    my $inherited = do { local $/ = undef; <$child> };
    close $child or die "the child failed: $?";
    is $inherited, '-MDevel::Cover', 'a nested prove in a fixture project cannot fail to load the module';
};

Gate::checked( 'coverage runs of forked children', $counted, at_least => 5 );

done_testing;
