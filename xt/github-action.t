use v5.36;
use Test2::V0;
use Cwd ();
use lib 't/e2e/lib', 't/lib';
use Fixture qw(write_file);
use Gate;
use PhysicalPath;
use Test::Mutation::Pool;
use Test::Mutation::Source;

my $checkout = Cwd::getcwd();
my $scratch  = PhysicalPath::temporary();
my $program  = q{require "$ENV{GITHUB_ACTION_PATH}/xt/bin/install-and-measure";};
my $runs     = 0;

chmod 0755, write_file( "$scratch/tools/cpanm", "#!$^X\n" . <<'PERL' ) or die "make the installer executable: $!";
use v5.36;
use File::Path ();
open my $calls, '>>', $ENV{CALLS} or die "calls: $!";
say {$calls} join q{ }, @ARGV;
close $calls or die "calls: $!";
exit   if $ARGV[0] eq '--version';
exit 2 if $ENV{REFUSED};
my $library = "$ARGV[4]/lib/perl5/Test/Mutation";
File::Path::make_path($library);
open my $module, '>', "$library/CLI.pm" or die "module: $!";
say {$module} 'package Test::Mutation::CLI; sub main { print "@_\n", grep { /^INPUT_/ } keys %ENV; return 3 } 1;';
close $module or die "module: $!";
PERL

sub performed (%env) {
    my $temp = "$scratch/" . $runs++;
    write_file( "$temp/calls", q{} );
    write_file( "$temp/step",  $program );
    local %ENV = (
        PATH               => "$scratch/tools",
        CALLS              => "$temp/calls",
        RUNNER_TEMP        => $temp,
        GITHUB_ACTION_PATH => $checkout,
        INPUT_DIRECTORY    => q{.},
        INPUT_SINCE        => q{},
        INPUT_MIN_SCORE    => q{},
        %env,
    );
    my $ran   = Test::Mutation::Pool::capture( [ $^X, "$temp/step" ], $scratch );
    my $calls = Test::Mutation::Source::read_bytes("$temp/calls") =~ s/\Q$temp\E/TEMP/gr;
    return { %$ran, calls => $calls };
}

subtest 'a job installs the command for itself and ends with the status of the measurement' => sub {
    my $ran     = performed();
    my $install = '--notest --from https://cpan.metacpan.org --local-lib-contained TEMP/test-mutation';
    is $ran->{calls}, "--version\n$install $checkout\n", 'the command goes to the temporary directory of the job';
    is [ $ran->@{qw(exit output)} ], [ 3, "::group::Install Test::Mutation\n::endgroup::\nrun -C .\n" ],
      'and it measures the project without the inputs in its environment'
      or diag $ran->{errors};
};

subtest 'an input with a value becomes one option' => sub {
    my %input = ( INPUT_DIRECTORY => 'apps/a b', INPUT_SINCE => '--force', INPUT_MIN_SCORE => 80 );
    like performed(%input)->{output}, qr{^run -C apps/a b --since=--force --min-score=80$}m, 'one word for each';
};

subtest 'the program rejects a job without an installer, and a failed installation' => sub {
    my $absent = performed( PATH => "$scratch/none" );
    is $absent->{exit}, 1, 'the job fails without cpanm';
    like $absent->{output}, qr/^::error::cpanm is missing[.]/m, 'and an annotation names it';
    my $failed = performed( REFUSED => 1 );
    is $failed->{exit}, 1, 'the job fails without the command';
    like $failed->{output}, qr/^::endgroup::\n::error::cpanm did not install Test::Mutation[.]/m,
      'and an annotation points at the open log';
};

Gate::checked( 'runs of the program', $runs, at_least => 4 );

done_testing;
