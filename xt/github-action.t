use v5.36;
use Test2::V0;
use Cwd      ();
use YAML::PP ();
use lib 't/e2e/lib', 't/lib';
use Fixture qw(write_file);
use Gate;
use PhysicalPath;
use Test::Mutation::Pool;
use Test::Mutation::Source;

my $checkout = Cwd::getcwd();
my $scratch  = PhysicalPath::temporary();
my $action   = declared();
my $program  = $action->{runs}{steps}[0]{run};
my $runs     = 0;

sub loaded ($path) {
    return YAML::PP->new( schema => ['Failsafe'] )->load_file($path);
}

sub declared () {
    return loaded('action.yml');
}

sub violations ($action) {
    my %unread = map { $_ => 1 } keys $action->{inputs}->%*;
    my @found;
    for my $step ( $action->{runs}{steps}->@* ) {
        push @found, "runs in $step->{shell}"     if $step->{shell} ne 'perl {0}';
        push @found, 'runs an expression as code' if index( $step->{run}, '${{' ) >= 0;
        for my $name ( sort keys $step->{env}->%* ) {
            my $input = lc( $name =~ s/\AINPUT_//r ) =~ tr/_/-/r;
            push @found, "fills $name from $step->{env}{$name}" if $step->{env}{$name} ne "\${{ inputs.$input }}";
            delete $unread{$input};
        }
    }
    return [ @found, map { "leaves $_ unread" } sort keys %unread ];
}

chmod 0755, write_file( "$scratch/tools/cpanm", "#!$^X\n" . <<'PERL' ) or die "make the installer executable: $!";
use v5.36;
use Cwd        ();
use File::Path ();
open my $calls, '>>', $ENV{CALLS} or die "calls: $!";
say {$calls} Cwd::getcwd(), ": @ARGV";
close $calls or die "calls: $!";
exit   if $ARGV[0] eq '--version';
exit 2 if $ENV{REFUSED};
my $library = "$ARGV[4]/lib/perl5/Test/Mutation";
File::Path::make_path($library);
open my $module, '>', "$library/CLI.pm" or die "module: $!";
say {$module} 'package Test::Mutation::CLI; use Cwd ();';
say {$module} 'sub main { print "@_\n", Cwd::getcwd(), "\n", grep { /^INPUT_/ } keys %ENV; return 3 } 1;';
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

subtest 'the rules reject an action that runs the text of an input or drops it' => sub {
    my $refused = sub ($change) {
        my $changed = declared();
        $change->( $changed, $changed->{runs}{steps}[0] );
        return violations($changed);
    };
    is $refused->( sub ( $action, $step ) { $step->{shell} = 'bash' } ), ['runs in bash'],
      'a shell that Windows takes from another Perl';
    is $refused->( sub ( $action, $step ) { $step->{run} .= '${{ inputs.since }}' } ), ['runs an expression as code'],
      'an input inside the program';
    is $refused->( sub ( $action, $step ) { $step->{env}{INPUT_SINCE} = 'main' } ), ['fills INPUT_SINCE from main'],
      'a variable without its input';
    is $refused->( sub ( $action, $step ) { $action->{inputs}{jobs} = {} } ), ['leaves jobs unread'],
      'an input without a variable';
    Gate::findings( 'github-action', violations($action) );
    Gate::checked( 'inputs of the action', scalar keys $action->{inputs}->%*, at_least => 3 );
};

subtest 'a job installs the command for itself and ends with the status of the measurement' => sub {
    my $ran     = performed();
    my $install = '--notest --from https://cpan.metacpan.org --local-lib-contained TEMP/test-mutation --verbose';
    is $ran->{calls}, "$scratch: --version\n$checkout: $install .\n",
      'cpanm installs the directory of the action, whose absolute path it takes for a module name on Windows';
    is [ $ran->@{qw(exit output)} ], [ 3, "::group::Install Test::Mutation\n::endgroup::\nrun -C .\n$scratch\n" ],
      'and the command measures the project from the first directory without the inputs in its environment'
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

subtest 'GitHub tries the action only after a change of its files' => sub {
    my $path     = '.github/workflows/check-action.yml';
    my $workflow = loaded($path);
    is $workflow->{on}, { pull_request => { paths => [ 'action.yml', 'xt/bin/install-and-measure', $path ] } },
      'another change starts no job';
    my ( $job, @others ) = values $workflow->{jobs}->%*;
    is $job->{strategy}, { 'fail-fast' => 'false', matrix => { runner => [qw(ubuntu-24.04 macos-15 windows-2025)] } },
      'each system that the guide names has its own job';
    is [ $job->@{qw(runs-on timeout-minutes)}, $job->{steps}[-1]{uses}, @others ],
      [ '${{ matrix.runner }}', 15, './' ], 'and a short job runs the action of its commit';
    is $job->{steps}[-2]{with}, { distribution => 'strawberry' }, 'with a Perl that loads compiled modules on Windows';
    like Test::Mutation::Source::read_bytes('docs/github-actions.md'), qr/`distribution: strawberry`/,
      'and the guide names that Perl';
};

subtest 'the guide shows a workflow with the action and explains each input' => sub {
    my $guide    = Test::Mutation::Source::read_bytes('docs/github-actions.md');
    my ($text)   = $guide =~ /^```yaml\n(.*?)^```$/ms;
    my $workflow = YAML::PP->new( schema => ['Failsafe'] )->load_string($text);
    my $step     = $workflow->{jobs}{measure}{steps}[-1];
    my @unknown  = grep { !$action->{inputs}{$_} } sort keys $step->{with}->%*;
    my @unnamed  = grep { $guide !~ /^`\Q$_\E` /m } sort keys $action->{inputs}->%*;
    is [ @unknown, @unnamed ], [], 'the step passes inputs of the action, and a sentence starts with each input';
    my ($repository) = Test::Mutation::Source::read_bytes('Makefile.PL') =~ m{'https://github[.]com/([^']+)'};
    like $step->{uses}, qr{\A\Q$repository\E\@v\d}, 'the step names the repository of the distribution';
    like Test::Mutation::Source::read_bytes('bin/mutation'), qr{F<docs/github-actions[.]md>},
      'the manual names the guide';
};

Gate::checked( 'runs of the program', $runs, at_least => 4 );

done_testing;
