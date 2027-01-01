use v5.36;
use Test2::V0;
use Cwd         ();
use File::Glob  ();
use JSON::PP    ();
use List::Util  ();
use Time::HiRes ();
use TOML::Tiny  ();
use lib 't/lib', 't/e2e/lib', 'xt/lib';
use PhysicalPath;
use Fixture qw(write_file);
use Gate;
use TaskGraph              ();
use Test::Mutation::Source ();

my $scratch     = PhysicalPath::temporary();
my $project     = "$scratch/project";
my $log         = "$scratch/events";
my $require_log = "$scratch/required-capabilities";
my $runner      = Cwd::abs_path('xt/bin') . '/record-release-check';

sub tool ( $name, $source ) {
    my $path = write_file( "$scratch/bin/$name", "#!/bin/sh\nset -eu\n$source" );
    chmod oct '755', $path or die "make $path executable: $!";
    return;
}

tool( 'gh', <<'SH' );
case "$1" in
    repo) printf '%s\n' "${CHECK_REPOSITORY:-fixture/distribution}" ;;
    api) printf 'github %s\n' "$*" >> "$CHECK_LOG" ;;
    *) exit 2 ;;
esac
SH
tool( 'mise', <<'SH' );
case "$*" in
    'run check ::: check-interpreters')
        printf '%s\n' "$*" >> "$CHECK_LOG"
        printf '%s\n' "${TEST_MUTATION_REQUIRE:-}" > "$CHECK_REQUIRE_LOG"
        if [ -n "${EDIT_DURING_CHECKS:-}" ]; then printf 'changed\n' >> source; fi
        if [ -n "${COMMIT_DURING_CHECKS:-}" ]; then
            git -c core.hooksPath=/dev/null -c commit.gpgsign=false -c user.name=Fixture \
                -c user.email=check@example.invalid commit --quiet --allow-empty -m 'Another commit'
        fi
        exit "${GATE_EXIT:-0}" ;;
    'run release-gate')
        printf 'run %s%s\n' "$(git rev-parse HEAD)" "${TEST_MUTATION_DISTRIBUTION:+ with an archive}" >> "$CHECK_LOG"
        if [ -n "${CHANGE_FILE:-}" ]; then printf 'changed\n' >> source; fi
        exit "${GATE_EXIT:-0}" ;;
    *) exit 2 ;;
esac
SH
tool( 'uname', "echo \"\${CHECK_HOST:-Darwin}\"\n" );

write_file( "$project/source",      "tracked\n" );
write_file( "$project/Makefile.PL", "my \$home  = 'https://github.com/fixture/distribution';\n" );
my @git = (
    'git',                      '-C', $project,               '-c',
    'core.hooksPath=/dev/null', '-c', 'commit.gpgsign=false', '-c',
    'user.name=Release check',  '-c', 'user.email=check@example.invalid'
);
system( @git, 'init', '-q' ) == 0 or die 'initialize the fixture';
system( @git, 'add',  q{.} ) == 0 or die 'stage the source';
system( @git, 'commit', '-qm', 'source' ) == 0 or die 'commit the source';
open my $head, q{-|}, @git, 'rev-parse', 'HEAD' or die 'read the fixture commit';
chomp( my $commit = readline $head );
close $head or die 'resolve the fixture commit';

sub run_in_project (@command) {
    write_file( $log,         q{} );
    write_file( $require_log, q{} );
    my $previous = Cwd::getcwd();
    chdir $project or die "enter $project: $!";
    local $ENV{PATH}              = "$scratch/bin:$ENV{PATH}";
    local $ENV{CHECK_LOG}         = $log;
    local $ENV{CHECK_REQUIRE_LOG} = $require_log;
    my $status = system(@command);
    chdir $previous or die "return to $previous: $!";
    return [ $status >> 8, Test::Mutation::Source::read_bytes($log) ];
}

sub record () { return run_in_project( 'sh', $runner ) }

sub run_mounts ($arguments) {
    my $options = run_arguments($arguments);
    my @options = split /\n/, $options;
    my @mounts;
    while (@options) {
        my $option = shift @options;
        if ( $option =~ /\A(?:--(?:mount|tmpfs|volume|volumes-from)|-v)\z/ ) {
            die "missing Docker option value for $option" if !@options;
            push @mounts, "$option=" . shift @options;
        }
        elsif ( $option =~ /\A(--(?:mount|tmpfs|volume|volumes-from))=(.*)\z/ || $option =~ /\A(-v)(.+)\z/ ) {
            push @mounts, "$1=$2";
        }
    }
    return \@mounts;
}

sub run_arguments ($arguments) {
    my ($options) = $arguments =~ /^run\n(.*?)^sha256:[a-f0-9]{64}\n/ms;
    die 'missing Docker run image' unless defined $options;
    return $options;
}

sub container_limits ($task) {
    my $text       = ref $task->{run} ? join "\n", $task->{run}->@* : $task->{run};
    my ($launcher) = $text =~ m{\Ash (xt/bin/[\w-]+)};
    $text = Test::Mutation::Source::read_bytes($launcher) if defined $launcher;
    my ($processors) = $text =~ /--cpus[ =](\d+)\b/    or die "no processor limit in $text";
    my ($memory)     = $text =~ /--memory[ =](\d+)g\b/ or die "no memory limit in $text";
    my ($versions)   = $text =~ /^for version in (.+); do$/m;
    my @containers   = split q{ }, $versions // 'one';
    return { processors => @containers * $processors, memory => @containers * $memory };
}

sub largest_demand ( $tasks, @campaigns ) {
    my ( %limits, %before );
    for my $campaign (@campaigns) {
        $limits{$campaign} = container_limits( $tasks->{$campaign} );
        my @earlier = grep { $before{$_} } ( $tasks->{$campaign}{wait_for} || [] )->@*;
        $before{$campaign} = { map { ( $_ => 1, $before{$_}->%* ) } @earlier };
    }
    my %largest;
    for my $selection ( 1 .. 2**@campaigns - 1 ) {
        my @together = map { $campaigns[$_] } grep { $selection & 1 << $_ } 0 .. $#campaigns;
        my %ended    = map { $before{$_}->%* } @together;
        next if grep { $ended{$_} } @together;
        for my $limit (qw(processors memory)) {
            my $sum = List::Util::sum( map { $limits{$_}{$limit} } @together );
            $largest{$limit} = List::Util::max( $sum, $largest{$limit} // 0 );
        }
    }
    return \%largest;
}

sub expected_mounts ($hints) {
    return bag {
        item('--tmpfs=/work:exec,size=3g,uid=1000,gid=1000,mode=0755');
        item('--tmpfs=/tmp:exec,size=512m,mode=1777');
        item(
            match(
                qr{\A--mount=type=bind,source=\Q$project\E/mutation-report/[.]self-measurement[.][^/,]+/candidate[.]bundle,target=/candidate[.]bundle,readonly\z}
            )
        );
        item("--mount=type=bind,source=$hints,target=/hints,readonly") if defined $hints;
        end;
    };
}

my ( $status, $events ) = record()->@*;
is $status, 0, 'the checked release can record success';
my @events = split /\n/, $events;
is scalar @events, 3, 'one gate runs between two status updates';
Gate::checked( 'commit status updates', scalar( grep { /\Agithub / } @events ), at_least => 2 );
like $events[0], qr{repos/fixture/distribution/statuses/$commit\b.*state=pending\b.*context=release/local\b},
  'the pending status identifies the checked commit';
is $events[1], "run $commit", 'the full local release gate checks that commit';
like $events[2], qr{repos/fixture/distribution/statuses/$commit\b.*state=success\b.*context=release/local\b},
  'success follows the completed gate';

subtest 'the recording command rejects a failed release gate' => sub {
    local $ENV{GATE_EXIT} = 19;
    my $failed = record();
    isnt $failed->[0], 0, 'a failed gate fails the command';
    like $failed->[1],   qr/state=failure\b/, 'a failure supersedes any earlier success';
    unlike $failed->[1], qr/state=success\b/, 'a failed gate cannot record success';
};
subtest 'the recording command rejects a host that cannot install the archive on macOS' => sub {
    local $ENV{CHECK_HOST} = 'Linux';
    my $refused = record();
    isnt $refused->[0], 0,   'another host cannot record a release check';
    is $refused->[1],   q{}, 'and it starts no gate and changes no status';
};
subtest 'the recording command rejects a candidate whose metadata names a former repository' => sub {
    local $ENV{CHECK_REPOSITORY} = 'renamed/distribution';
    my $refused = record();
    isnt $refused->[0], 0,   'CPAN would keep the former name of a renamed repository';
    is $refused->[1],   q{}, 'so the command starts no gate and changes no status';
};
subtest 'the recording command ignores an archive that the environment names' => sub {
    local $ENV{TEST_MUTATION_DISTRIBUTION} = 'earlier.tar.gz';
    like record()->[1], qr/^run $commit$/m, 'so the gate installs the archive that it builds';
};
subtest 'the pre-push gate checks the same clean commit on every interpreter' => sub {
    my $task = TOML::Tiny::from_toml( Test::Mutation::Source::read_bytes('mise.toml') )->{tasks}{'check-ci'}{run};
    my $drivers =
      TOML::Tiny::from_toml( Test::Mutation::Source::read_bytes('xt/interpreters.toml') )->{driver}{require};
    my ($newest) = sort { version->parse("v$b") <=> version->parse("v$a") } keys %$drivers;
    my $check = sub { return run_in_project( 'sh', '-ec', $task ) };
    is $check->(), [ 0, "run check ::: check-interpreters\n" ], 'the clean commit receives both checks at once';
    is Test::Mutation::Source::read_bytes($require_log), "$drivers->{$newest}\n",
      'the pinned Perl needs every capability of the newest driver series';
    my $untracked = write_file( "$project/local-only.t", "uncommitted test\n" );
    my $dirty     = $check->();
    isnt $dirty->[0], 0,   'an uncommitted test fails the pre-push check';
    is $dirty->[1],   q{}, 'the mismatched checkout starts no expensive checks';
    unlink $untracked or die "remove the temporary test: $!";

    {
        local $ENV{GATE_EXIT} = 5;
        is $check->()->[0], 5, 'a failed check fails the pre-push gate';
    }
    {
        local $ENV{EDIT_DURING_CHECKS} = 1;
        isnt $check->()->[0], 0, 'an edit during the checks invalidates the result';
        write_file( "$project/source", "tracked\n" );
    }
    local $ENV{COMMIT_DURING_CHECKS} = 1;
    isnt $check->()->[0], 0, 'a different clean commit cannot inherit the local result';
};
subtest 'the gates reject an edit that the file monitor of Git misses' => sub {
    tool( 'silent-monitor', "printf 'nothing changed\\0'\n" );
    system( @git, 'config', 'core.fsmonitor', "$scratch/bin/silent-monitor" ) == 0 or die 'add the silent monitor';
    my $task = TOML::Tiny::from_toml( Test::Mutation::Source::read_bytes('mise.toml') )->{tasks}{'check-ci'}{run};
    local @ENV{qw(EDIT_DURING_CHECKS CHANGE_FILE)} = ( 1, 1 );
    isnt run_in_project( 'sh', '-ec', $task )->[0], 0, 'the pre-push gate reads the files itself';
    write_file( "$project/source", "tracked\n" );
    like record()->[1], qr/state=failure\b/, 'and so does the recording command';
    write_file( "$project/source", "tracked\n" );
    system( @git, 'config', '--unset', 'core.fsmonitor' ) == 0 or die 'remove the silent monitor';
};
{
    local $ENV{CHANGE_FILE} = 1;
    my $changed = record();
    isnt $changed->[0], 0, 'a source edit during measurement fails the command';
    like $changed->[1], qr/state=failure\b/, 'changed sources invalidate the measurement';
}
my $dirty = record();
isnt $dirty->[0], 0,   'a dirty checkout is refused before testing';
is $dirty->[1],   q{}, 'a dirty checkout starts no gate and changes no status';
subtest 'a memory event invalidates a successful self measurement' => sub {
    my $dockerfile = Test::Mutation::Source::read_bytes('xt/realworld/Dockerfile');
    like $dockerfile, qr{perl xt/bin/run-with-memory-check .*perl xt/bin/confirm-self-measurement},
      'the container checks memory events around the measurement';
    like $dockerfile,
      qr{perl xt/bin/run-with-memory-check .*prlimit --as=1073741824:1073741824 -- perl xt/bin/confirm-self-measurement},
      'each measurement process inherits an address-space limit below the container boundary';
    like $dockerfile, qr{if \[ .*?\$memory_checked.*? = checked \] && \[ -f mutation-report/mutation.json \]},
      'only a memory check can authorize the container to return a report';
    my $guard    = Cwd::abs_path('xt/bin') . '/run-with-memory-check';
    my $counters = "$scratch/memory.events";
    my $run      = sub ( $before, $after, $status ) {
        write_file( $counters, $before );
        my $command = 'printf "%s" "$2" > "$1.next" && mv "$1.next" "$1"; printf "checked\\n"; exit "$3"';
        return run_in_project( 'sh', '-c', 'log=$1; shift; "$@" > "$log"',
            'fixture', $log, $^X, $guard, $counters, 'sh', '-c', $command, 'child', $counters, $after, $status );
    };
    my $normal = "oom 0\noom_kill 0\nmax 0\n";
    is $run->( $normal, "max 2\noom 0\noom_kill 0\n", 0 ), [ 0, "checked\n" ],
      'reclaim without exhaustion permits a clean result';
    is $run->( $normal, $normal, 19 ), [ 19, "checked\n" ],
      'an ordinary measurement failure can still return a diagnostic report';
    is $run->( $normal,        "oom 1\noom_kill 0\n", 0 ), [ 1, q{} ], 'an allocation failure withholds the report';
    is $run->( $normal,        "oom 0\noom_kill 1\n", 0 ), [ 1, q{} ], 'a killed child withholds the report';
    is $run->( "oom_kill 0\n", "oom_kill 1\n",        0 ), [ 1, q{} ], 'the legacy memory controller reports OOM kills';
    is $run->( "oom\noom_kill 0\n", $normal, 0 ), [ 1, q{} ], 'a malformed counter cannot authorize a report';
    is $run->( "max 1\n",           $normal, 0 ), [ 1, q{} ], 'a missing counter refuses to start the measurement';
    is Test::Mutation::Source::read_bytes($counters), "max 1\n", 'the child cannot run without memory accounting';

    write_file( $counters, $normal );
    my $completed = "$scratch/memory-command-completed";
    my $command   = 'printf "%s" "$2" > "$1.next" && mv "$1.next" "$1"; sleep 3; printf done > "$3"';
    my $started   = Time::HiRes::time();
    my $aborted   = run_in_project( 'sh', '-c', 'log=$1; shift; "$@" > "$log"',
        'fixture', $log, $^X, $guard, $counters, 'sh', '-c', $command, 'child', $counters,
        "oom 1\noom_kill 0\nmax 0\n", $completed );
    my $elapsed = Time::HiRes::time() - $started;
    is $aborted->[0], 1, 'a memory event fails a running measurement';
    cmp_ok $elapsed, '<', 2.5, 'the memory event stops the measurement before its command finishes';
    ok !-e $completed, 'the stopped measurement cannot complete later work';
};
subtest 'the local release tasks run a cold measurement in a bounded container' => sub {
    my $config = TOML::Tiny::from_toml( Test::Mutation::Source::read_bytes('mise.toml') );
    my $tasks  = $config->{tasks};
    my $inside = 'sh xt/bin/run-in-private-container ';
    my $quoted = $inside . 'sh xt/bin/run-in-quoted-temporary-directory ';
    is $tasks->{test}{run}, $quoted . 'prove -lr -j3 t/unit t/assumptions t/contract t/discovery',
      'component tests use the private campaign launcher and a quoted temporary directory';
    is $tasks->{'test-shim'}{run}, $quoted . 'prove -l t/shim',
      'shim tests use the private campaign launcher and a quoted temporary directory';
    is $tasks->{e2e}{run}, $quoted . 'prove -l -j2 t/e2e',
      'end-to-end tests use the private campaign launcher and a quoted temporary directory';
    is $tasks->{gate}{run}, $inside . 'prove -l -j3 xt', 'author tests use the private campaign launcher';
    is [ sort( ( $tasks->{gate}{depends} || [] )->@* ) ], [qw(discover-fast test test-shim)],
      'the author tests wait for the campaigns that their distribution checks repeat or compete with';
    is $tasks->{'discover-fast'}{depends}, ['test'], 'fast discovery waits for its overlapping component tests';
    is $tasks->{'discover-fast'}{run}, $inside . 'prove -l xt/discovery',
      'fast discovery owns the campaign resources until every file finishes';
    is $tasks->{discover}{run}, $inside . 'prove -l -j4 xt/discovery',
      'full discovery uses the private campaign launcher';
    is $tasks->{coverage}{run}, $inside . 'perl xt/bin/measure-coverage', 'coverage uses the private campaign launcher';
    is $tasks->{'verify-install'}{run}, 'prove -lv xt/install',
      'native installed-driver verification runs on the selected host';
    is $tasks->{'verify-install-linux'}{run}, $inside . 'prove -lv xt/install',
      'Linux installed-driver verification uses the private campaign launcher';
    is $tasks->{'record-release-check'}{run}, 'sh xt/bin/record-release-check',
      'the recording task executes the checked release script';
    is $tasks->{'campaign-architectures'}{run}, 'sh xt/bin/check-campaign-architectures',
      'one maintained task builds every campaign package architecture';
    ok scalar grep( { $_ eq 'campaign-architectures' } $tasks->{'check-components'}{depends}->@* ),
      'the local pull-request gate checks both campaign architectures';
    is $tasks->{check}{run}, [ 'mise run check-components', 'mise run e2e' ],
      'the end-to-end tests wait for the component checks that compete with them';
    my @release   = $tasks->{'release-gate'}{run}->@*;
    my @campaigns = grep { !/\Acheck/ }
      map { $_ eq 'release-compatibility' ? TaskGraph::started( $tasks->{$_}{run} ) : $_ }
      TaskGraph::started( $release[0] );
    is largest_demand( $tasks, @campaigns ), { processors => 12, memory => 12 },
      'the campaigns that can overlap reach the limit of twelve processors and 12 GiB';
    is $release[0], 'mise run check-on-windows ::: check ::: check-interpreters ::: release-compatibility',
      'the Windows machine works beside every stage before the archive';
    is $release[-1], 'mise run mutation-gate', 'the full inventory runs after compatibility and installation checks';
    is $tasks->{'release-compatibility'}{run},
      'mise run proofs ::: shim-mutation ::: coverage ::: discover ::: realworld',
      'the proofs and the campaigns run beside each other';
    my %waits = map { $_ => $tasks->{$_}{wait_for} } grep { $tasks->{$_}{wait_for} } keys %$tasks;
    is \%waits,
      {
        'release-compatibility' => [qw(check check-interpreters)],
        discover                => ['proofs'],
        realworld               => [qw(shim-mutation discover)],
      },
      'the campaigns wait for the component checks, and the largest one waits for two others';
    my @steps = $tasks->{'mutation-gate'}{run}->@*;
    is [ @steps[ 0, 2 ] ], [ 'mise run discover-mutants', 'prove -l xt/release' ],
      'the corpus runs before the full inventory and the resulting report is verified';
    is $steps[1], 'sh xt/bin/measure-self-in-container', 'self-measurement runs through the container launcher';
    is $tasks->{mutation}{run},           $steps[1],                       'the developer task uses the same isolation';
    is $tasks->{'discover-mutants'}{run}, "$steps[1] prove -l xt/mutants", 'the corpus also runs in isolation';
    tool( 'docker', <<'SH' );
if [ "$1" = run ]; then
    printf 'distribution=%s\n' "${TEST_MUTATION_DISTRIBUTION:-}" >> "$CHECK_LOG"
fi
printf '%s\n' "$@" >> "$CHECK_LOG"
case "$1" in
    build) printf 'sha256:%064d\n' 1 ;;
    run)
        if [ -z "${MISSING_REPORT:-}" ]; then printf '%s\n' '{}'; fi
        exit "${MEASURE_EXIT:-0}" ;;
    *) exit 2 ;;
esac
SH
    my $directory = "$scratch/prior reports";
    write_file( "$directory/one.json",      q{} );
    write_file( "$directory/two days.json", q{} );
    local $ENV{TEST_MUTATION_DETECTOR_DIR} = $directory;
    write_file( "$project/source", "tracked\n" );
    my $script = Cwd::abs_path('xt/bin') . '/measure-self-in-container';
    my ( $exit, $arguments ) = run_in_project( 'sh', $script )->@*;
    is $exit, 0, 'the container supplies a report';

    for my $setting (
        '--pid=',                           '--network=none',
        '--read-only',                      '--cap-drop=ALL',
        '--security-opt=no-new-privileges', '--user=1000:1000',
        '--cpus=6',                         '--memory=8g',
        '--memory-swap=8g',                 '--pids-limit=1024'
      )
    {
        like $arguments, qr/^\Q$setting\E$/m, "self-measurement passes $setting to Docker";
    }
    is run_mounts($arguments), expected_mounts($directory),
      'only the read-only bundle and detector hints come from the host';
    for my $extra ( "--mount\ntype=bind,source=$scratch,target=/extra", "-v$scratch:/extra", '--volumes-from=extra' ) {
        my $changed = $arguments =~ s/(?=^sha256:)/$extra\n/rm;
        isnt run_mounts($changed), expected_mounts($directory), 'an additional mount fails the isolation check';
    }
    is Test::Mutation::Source::read_bytes("$project/mutation-report/mutation.json"), "{}\n",
      'the release reads the new report from the container';

    local $ENV{TEST_MUTATION_DETECTOR_DIR} = q{};
    my $fresh = run_in_project( 'sh', $script );
    is $fresh->[0],               0,                      'the full measurement can run without earlier reports';
    is run_mounts( $fresh->[1] ), expected_mounts(undef), 'a fresh run mounts only the read-only bundle from the host';

    {
        local $ENV{MISSING_REPORT} = 1;
        isnt run_in_project( 'sh', $script )->[0], 0, 'a missing report rejects the run despite an earlier report';
        my $corpus = run_in_project( 'sh', $script, qw(prove -l xt/mutants) );
        is $corpus->[0], 0, 'the corpus requires its own test exit and no self-measurement report';
        is run_mounts( $corpus->[1] ), expected_mounts(undef),
          'the corpus mounts only the read-only bundle from the host';
        like $corpus->[1], qr/^prove\n-l\nxt\/mutants\n\z/m, 'the test command reaches the isolated runtime';
        like $corpus->[1], qr/^--cpus=6\n--memory=8g\n--memory-swap=8g$/m,
          'the corpus runs under the limits of the self-measurement';
    }
    my $unknown = run_in_project( 'sh', $script, 'unsupported' );
    isnt $unknown->[0], 0,   'the launcher rejects an unsupported check';
    is $unknown->[1],   q{}, 'the invalid check starts no container';
    local $ENV{MEASURE_EXIT} = 19;
    is run_in_project( 'sh', $script )->[0], 19, 'the gate rejects the container failure';
};

subtest 'a self-measurement can cover the changed lines or the named files alone' => sub {
    my $script    = Cwd::abs_path('xt/bin') . '/measure-self-in-container';
    my $forwarded = sub (@arguments) {
        my ( $exit, $calls ) = run_in_project( 'sh', $script, @arguments )->@*;
        my ($container) = $calls =~ /^run\n.*^sha256:[a-f0-9]{64}\n(.*)\z/ms;
        return [ $exit, defined $container ? [ split /\n/, $container ] : $calls ];
    };
    chomp( my $fork = qx{git -C "$project" rev-parse HEAD} );
    my $later =
      qx{git -C "$project" -c user.name=Fixture -c user.email=check\@example.invalid commit-tree -p HEAD -m later "HEAD^{tree}"};
    chomp $later;
    system( @git, 'update-ref', 'refs/heads/base', $later ) == 0 or die 'move the base branch';

    is $forwarded->(), [ 0, ['measure'] ], 'no argument measures the whole project';
    is $forwarded->( '--since', 'base', 'source:1-3' ), [ 0, [ 'measure', '--since', $fork, 'source:1-3' ] ],
      'the container receives the commit where the branch left its base and the named lines';
    is $forwarded->('source'), [ 0, [ 'measure', 'source' ] ], 'a named file needs no revision';
    is $forwarded->("$project/source:1-3"), [ 0, [ 'measure', 'source:1-3' ] ],
      'the container receives the path below the checkout for a full path';
    {
        my $directory = "$scratch/earlier reports";
        write_file( "$directory/one.json", q{} );
        local $ENV{TEST_MUTATION_DETECTOR_DIR} = $directory;
        like run_in_project( 'sh', $script, 'source' )->[1],
          qr/^type=bind,source=\Q$directory\E,target=\/hints,readonly$/m,
          'a narrowed measurement receives the detector hints';
    }
    for my $refused ( [ '--since', 'missing' ], ['--since'], ['--no-cache'], ['missing.pm'], [ 'source', '--shard' ] ) {
        is $forwarded->(@$refused), [ 2, q{} ], "'@$refused' starts no container";
    }
    is $forwarded->($_), [ 2, q{} ], "$_ is outside the candidate commit and starts no container"
      for $runner, '../events', write_file( "$project/draft", q{} );
};

subtest 'the image gives the measurement its selection and every earlier report' => sub {
    my ($stage) =
      Test::Mutation::Source::read_bytes('xt/realworld/Dockerfile') =~ /^FROM tool AS measure-self\n(.*?)^FROM /ms;
    my ($encoded) = $stage =~ /^ENTRYPOINT (\[.*?\])\n/ms;
    my $entry     = JSON::PP->new->decode( $encoded =~ s/\\\n//gr );
    my $inside    = "$scratch/image";
    my $program   = $entry->[2] =~ s{(?<=[ =])/(?=(?:work|hints|candidate)\b)}{$inside/}gr;
    my %fake      = (
        git  => "mkdir -p \"\$4\"\n",
        perl => "printf '%s\\n' \"\$@\" >> \"\$CHECK_LOG\"\nmkdir -p mutation-report\n"
          . "echo '{}' > mutation-report/mutation.json\necho checked\n",
    );
    for my $name ( sort keys %fake ) {
        my $path = write_file( "$inside/bin/$name", "#!/bin/sh\nset -eu\n$fake{$name}" );
        chmod oct '755', $path or die "make $path executable: $!";
    }
    my @reports = map { write_file( "$inside/hints/$_.json", q{} ) } 'one', 'two days';
    for my $selected ( [], [ '--since', $commit, 'lib/Some.pm:1-3' ] ) {
        my ( $exit, $calls ) = run_in_project( 'env', "PATH=$inside/bin:$ENV{PATH}", $entry->@[ 0, 1 ],
            $program, 'sh', 'measure', @$selected )->@*;
        my ($received) = $calls =~ m{^xt/bin/confirm-self-measurement\n(.*)\z}ms;
        is [ $exit, split /\n/, $received ], [ 0, @$selected, q{--}, @reports ],
          @$selected ? 'a selection precedes the reports' : 'a whole measurement reads the reports alone';
    }
};

subtest 'the shim measurement runs its three interpreters at once and rejects each failure' => sub {
    my $tasks = TOML::Tiny::from_toml( Test::Mutation::Source::read_bytes('mise.toml') )->{tasks};
    is $tasks->{'shim-mutation'}{run}, 'sh xt/bin/measure-shim-interpreters',
      'the release task starts the parallel shim launcher';
    my $fake = write_file( "$scratch/shim-bin/docker", <<'SH' );
#!/bin/sh
set -eu
case "$1" in
    build) printf '%s\n' 'sha256:shim' ;;
    run)
        for version; do :; done
        printf 'start %s\n' "$*" >> "$SHIM_LOG"
        waited=0
        while [ "$(grep -c '^start ' "$SHIM_LOG")" -lt 3 ]; do
            waited=$((waited + 1))
            if [ "$waited" -gt 2400 ]; then printf 'alone %s\n' "$version"; exit 9; fi
            sleep 0.05
        done
        printf 'measured %s\n' "$version"
        if [ "${FAIL_VERSION:-}" = "$version" ]; then exit 7; fi ;;
    *) exit 2 ;;
esac
SH
    chmod oct '755', $fake or die "make $fake executable: $!";
    my $launcher = Cwd::abs_path('xt/bin') . '/measure-shim-interpreters';
    my $measure  = sub ( $fail = q{} ) {
        my $shim_log = "$scratch/shim-starts";
        write_file( $shim_log, q{} );
        local $ENV{PATH}         = "$scratch/shim-bin:$ENV{PATH}";
        local $ENV{SHIM_LOG}     = $shim_log;
        local $ENV{FAIL_VERSION} = $fail;
        my $previous = Cwd::getcwd();
        chdir $project or die "enter $project: $!";
        open my $run, q{-|}, 'sh', $launcher or die "start the shim launcher: $!";
        my $output = do { local $/ = undef; readline $run };
        close $run;
        my $exit = $? >> 8;
        chdir $previous or die "return to $previous: $!";
        return ( $exit, $output, Test::Mutation::Source::read_bytes($shim_log) );
    };

    my ( $passed, $output, $starts ) = $measure->();
    is $passed, 0, 'three passing interpreters pass the task';
    is [ $output =~ /^measured (\S+)$/mg ], [qw(5.10.1 5.14.4 5.18.4)],
      'every interpreter finishes after all three start, and its output stays whole in a fixed order';
    unlike $output, qr/^alone /m, 'no interpreter waits for the others to finish';
    for my $setting ( '--cpus 2', '--memory 1g', '--read-only', '--network none', '--cap-drop ALL', ':/repo:ro' ) {
        is scalar( () = $starts =~ /\Q$setting\E/g ), 3, "each container receives $setting";
    }
    is scalar( () = $starts =~ m{ sha256:shim 5[.]\d+[.]\d+$}mg ), 3,
      'every interpreter runs the image ID that this launch built, so a retagged image reaches none of them';

    my ( $failed, $report ) = $measure->('5.14.4');
    isnt $failed, 0, 'one failed interpreter rejects the task';
    like $report, qr/^The shim measurement failed on Perl 5[.]14[.]4 with status 7[.]$/m,
      'the task names the failed interpreter and its status';
    is [ $report =~ /^measured (\S+)$/mg ], [qw(5.10.1 5.14.4 5.18.4)],
      'a failure still reports the output of every interpreter';
};

subtest 'a stopped campaign stops its containers' => sub {
    my $tasks = TOML::Tiny::from_toml( Test::Mutation::Source::read_bytes('mise.toml') )->{tasks};
    my $stage = "$scratch/stage";
    my %fake  = ( perl => 'exit 0', mktemp => <<'MKTEMP', docker => <<'SH' );
exec /usr/bin/mktemp -d "${0%/bin/*}/temporary/XXXXXXXX"
MKTEMP
case "$1" in
    version) echo arm64 ;;
    build) printf 'sha256:%064d\n' 1 ;;
    run)
        received=0
        sleep 10 &
        case " $* " in
            *' --init '*)
                trap 'received=$((received + 1))
                    [ "$received" -lt 3 ] || exit 1
                    [ -e "$CHECK_LOG.created" ] || { kill "$!"; echo stopped >> "$CHECK_LOG"; exit 143; }' TERM ;;
            *) trap '' TERM ;;
        esac
        echo run >> "$CHECK_LOG"
        until wait "$!"; do :; done ;;
    *) exit 2 ;;
esac
SH
    for my $name ( sort keys %fake ) {
        my $path = write_file( "$stage/bin/$name", "#!/bin/sh\nset -eu\n$fake{$name}\n" );
        chmod oct '755', $path or die "make $path executable: $!";
    }
    system( @git, 'clone', '-q', q{.}, "$stage/project" ) == 0 or die 'copy the project';
    for my $directory (qw(project/mutation-report temporary)) {
        mkdir "$stage/$directory" or die "make $directory: $!";
    }
    for my $read (qw(t xt)) {
        symlink Cwd::abs_path($read), "$stage/project/$read" or die "link $read: $!";
    }
    local $ENV{PATH}      = "$stage/bin:$ENV{PATH}";
    local $ENV{CHECK_LOG} = "$stage/events";
    my $seen = sub ($event) {
        my $written = Test::Mutation::Source::read_bytes("$stage/events");
        return [ scalar( () = $written =~ /^$event$/mg ), scalar( () = File::Glob::bsd_glob("$stage/temporary/*") ) ];
    };

    my %campaigns = (
        ( map { $_ => [ 1, 1, $tasks->{$_}{run} ] } qw(mutation proofs) ),
        'shim-mutation' => [ 3, 1, $tasks->{'shim-mutation'}{run} ],
        realworld       => [ 1, 0, grep { /docker run/ } $tasks->{realworld}{run}->@* ],
    );
    for my $name ( sort keys %campaigns ) {
        my ( $containers, $directories, $command ) = $campaigns{$name}->@*;
        write_file( "$stage/$_", q{} ) for qw(events events.created);
        my $pid = fork // die "start $name: $!";
        if ( !$pid ) {
            chdir "$stage/project" or die "enter the project: $!";
            open STDOUT, '>',  "$stage/output" or die "open the output: $!";
            open STDERR, '>&', \*STDOUT        or die "join the error output: $!";
            exec 'bash', '-ec', $command or die "start $name: $!";
        }
        for ( 1 .. 2400 ) {
            last if $seen->('run')->[0] == $containers;
            Time::HiRes::sleep(0.05);
        }
        is $seen->('run'), [ $containers, $directories ], "$name starts its containers"
          or diag Test::Mutation::Source::read_bytes("$stage/output");
        kill TERM => $pid;
        Time::HiRes::sleep(0.2);
        unlink "$stage/events.created" or die "start the containers of $name: $!";
        kill TERM => $pid;
        waitpid $pid, 0;
        isnt $?,               0,                  "the stopped $name fails";
        is $seen->('stopped'), [ $containers, 0 ], "$name ends after its containers and leaves no temporary directory";
    }
};

subtest 'the quoted temporary directory holds a space, an apostrophe, and a letter outside ASCII' => sub {
    my $wrapper = Cwd::abs_path('xt/bin') . '/run-in-quoted-temporary-directory';
    my $base    = PhysicalPath::temporary();
    local $ENV{TMPDIR} = $base;
    open my $child, q{-|}, 'sh', $wrapper, $^X, '-e', 'print $ENV{TMPDIR}' or die "run the wrapper: $!";
    my $named = do { local $/ = undef; readline $child };
    close $child or die "the wrapper failed: $?";
    is $named, "$base/the caf\xc3\xa9's directory",
      'the command gets the quoted directory below the temporary directory';
    ok -d $named, 'and the directory exists before the command starts';
    is system( 'sh', $wrapper ) >> 8, 2, 'the wrapper refuses to run without a command';
};

subtest 'the private campaign launcher denies host authority' => sub {
    my $launcher = Test::Mutation::Source::read_bytes('xt/bin/run-in-private-container');
    my $image    = Test::Mutation::Source::read_bytes('xt/realworld/Dockerfile');
    my $architecture_check =
      -f 'xt/bin/check-campaign-architectures'
      ? Test::Mutation::Source::read_bytes('xt/bin/check-campaign-architectures')
      : q{};
    like $launcher, qr/docker build --quiet --target campaign\b/, 'the launcher selects the campaign image';
    like $image,    qr/^FROM measure-self AS campaign$/m,         'the campaign extends the measured environment';
    like $image, qr/^FROM perl\@sha256:[0-9a-f]{64} AS hosted-gate-tools$/m,
      'the package check is independent of the Perl dependency build';
    like $image, qr/^FROM hosted-gate-tools AS tool$/m, 'every hosted test image inherits the checked packages';
    like $architecture_check, qr/for platform in linux\/amd64 linux\/arm64/,
      'the package check names both supported container architectures';
    like $architecture_check,
      qr/docker build --quiet --platform "\$\{platform\}" --target campaign --file xt\/realworld\/Dockerfile [.]$/m,
      'each architecture builds the complete campaign dependencies';
    like $image, qr/^COPY xt\/bin\/base-apt-snapshot \/usr\/local\/bin\/base-apt-snapshot$/m,
      'the campaign includes the checked snapshot selector';
    like $image, qr/\bbase-apt-snapshot \/etc\/apt\/sources[.]list[.]d\/debian[.]sources\b/,
      'the campaign restores the repositories recorded by its base image';
    my $apt_sources = '-o Dir::Etc::sourcelist=/etc/apt/sources.list.d/debian.sources -o Dir::Etc::sourceparts=-';
    is scalar( () = $image =~ /\bapt-get \Q$apt_sources\E (?:update|install)\b/g ), 2,
      'APT reads only the checked snapshot file for both operations';
    like $image, qr/apt-get \Q$apt_sources\E install .*\bjq\b.*\btime\b/, 'the campaign supplies the hosted gate tools';
    unlike $image, qr/apt-get install [^\n]*\b(?:jq|time)=/,
      'the immutable snapshot selects the binary build for each architecture';
    unlike $launcher, qr/Linux\)\s*exec/,                   'Linux campaigns cannot bypass the outer PID namespace';
    like $launcher,   qr/Linux\s*\|\s*Darwin\)\s*;;/,       'Linux and macOS share the container boundary';
    unlike $launcher, qr/--pid(?:=|\s)/,                    'the container keeps the default private PID namespace';
    like $launcher,   qr/--network=none\b/,                 'the container has no network';
    like $launcher,   qr/--read-only\b/,                    'the container root is read only';
    like $launcher,   qr/--cap-drop=ALL\b/,                 'the container has no ambient capabilities';
    like $launcher,   qr/--security-opt=no-new-privileges/, 'the container cannot gain privileges';
    like $launcher,   qr/--user=1000:1000\b/,               'the container does not run as root';
    like $launcher,   qr/--cpus=3\b/,                       'the container has a CPU limit';
    like $launcher,   qr/--memory=4g\b/,                    'the container has a memory limit';
    like $launcher,   qr/--pids-limit=1024\b/,              'the container has a process limit';
    like $launcher, qr/git config --global --add safe[.]directory \/repo; exec/,
      'the container trusts the exact source directory before running a command';
    unlike $launcher, qr/safe[.]directory\s+(?:["'])?[*]/, 'the container never trusts every Git checkout';
    unlike $launcher, qr/--privileged\b/,                  'privileged containers are forbidden';
    unlike $launcher, qr{docker\.sock},                    'the Docker control socket is forbidden';
};
subtest 'the isolated Linux install uses bundled dependencies' => sub {
    my $image     = Test::Mutation::Source::read_bytes('xt/realworld/Dockerfile');
    my $installer = Test::Mutation::Source::read_bytes('xt/install/example.t');
    like $image, qr/carton install --deployment .*--without develop/,
      'the image installs the locked non-development dependencies while it has network access';
    like $image, qr/carton bundle/, 'the image creates a cpanm-compatible dependency bundle';
    like $image, qr/^ENV TEST_MUTATION_CPAN_MIRROR=file:\/\/\/opt\/release\/vendor\/cache$/m,
      'the offline runtime names its read-only dependency bundle';
    like $installer, qr/\$ENV\{TEST_MUTATION_CPAN_MIRROR\}.*https:\/\/cpan[.]metacpan[.]org/,
      'native installs retain CPAN as the default source';
    like $installer, qr/\$installer, '--from', \$mirror, '-L', \$prefix \);/,
      'the clean installation reads dependencies from the selected source';
    like $installer, qr/\[ '--notest', '--installdeps' \], \\\@tests \)/,
      'the installation skips the tests of the dependencies before it runs those of the archive';
};
subtest 'the private campaign launcher hands over a copy of the checkout and the declared environment' => sub {
    tool( 'docker', <<'SH' );
printf '%s\n' "$@" >> "$CHECK_LOG"
if [ "$1" = "${REFUSED_CALL:-}" ]; then exit 9; fi
case "$1 $2" in
    'build --quiet') printf 'sha256:%064d\n' 1 ;;
    'create '*) ;;
    'cp --quiet') if [ -n "${RECEIVED_COPY:-}" ]; then cp -R "$3" "$RECEIVED_COPY"; fi ;;
    'run --init')
        printf 'distribution=%s\n' "${TEST_MUTATION_DISTRIBUTION:-}" >> "$CHECK_LOG"
        if [ -n "${LAUNCHER_PID:-}" ]; then
            trap 'kill -TERM "$(cat "$LAUNCHER_PID")"; touch "$LAUNCHER_PID.request"' TERM
            kill -TERM "$(cat "$LAUNCHER_PID")"
            waited=0
            until [ -e "$LAUNCHER_PID.$CLIENT_ENDS_AFTER" ]; do
                waited=$((waited + 1))
                if [ "$waited" -gt 1200 ]; then exit 9; fi
                sleep 0.1
            done
            echo ended >> "$CHECK_LOG"
        fi ;;
    'rm --force')
        for name; do :; done
        if [ "${CLIENT_ENDS_AFTER:-}" = request ] && ! grep -q '^ended$' "$CHECK_LOG"; then
            printf 'No such container: %s\n' "$name" >&2
        else
            if [ -n "${LAUNCHER_PID:-}" ]; then
                printf 'removed=%s\n' "$name" >> "$CHECK_LOG"
                touch "$LAUNCHER_PID.removal"
            fi
            printf '%s\n' "$name"
        fi ;;
    *) exit 2 ;;
esac
SH
    write_file( "$project/.gitignore",        "/ignored\n/forced\n" );
    write_file( "$project/.git/info/exclude", "/excluded\n" );
    write_file( "$project/removed",           "tracked\n" );
    system( @git, 'add',    '.gitignore', 'removed' ) == 0           or die 'stage the files of the copy';
    system( @git, 'commit', '-qm',        'Files of the copy' ) == 0 or die 'commit the files of the copy';
    unlink "$project/removed" or die "remove a tracked file: $!";
    write_file( "$project/$_", "$_\n" ) for qw(source untracked forced ignored excluded);
    system( @git, 'add', '--force', 'forced' ) == 0 or die 'stage an ignored file';

    my $launcher = Cwd::abs_path('xt/bin') . '/run-in-private-container';
    my $injected = "$scratch/injected";
    my %forward  = (
        TEST_MUTATION_REQUIRE => "class; touch $injected",
        DISCOVERY_TIER        => 'full',
        DISCOVERY_SEED        => '112358',
    );
    local @ENV{ keys %forward } = values %forward;
    my $copy = "$scratch/received";
    my ( $launch_status, $arguments ) =
      run_in_project( 'env', "RECEIVED_COPY=$copy", 'sh', $launcher, qw(prove -l xt/discovery) )->@*;
    is $launch_status, 0, 'the launcher accepts declared control environment';
    is [ $arguments =~ /^(build|create|cp|run|rm)$/mg ], [qw(build create cp run rm rm)],
      'the container runs on the volume of a filled container, and the launcher then removes both';
    my @received = map { -e "$copy/$_" ? Test::Mutation::Source::read_bytes("$copy/$_") : 'absent' }
      qw(source untracked forced ignored excluded removed);
    is \@received, [ "source\n", "untracked\n", "forced\n", 'absent', 'absent', 'absent' ],
      'the copy holds each file that Git would record, with its uncommitted text';
    is qx{git -C "$copy" rev-parse HEAD}, qx{git -C "$project" rev-parse HEAD}, 'the copy names the same commit';
    my ( $sent, $carrier ) = $arguments =~ m{^cp\n--quiet\n(/.+)/[.]\n([\w.-]+):/repo$}m;
    ok defined $sent && !-e $sent, 'the launcher removes the temporary directory that it copied';
    is qx{git -C "$copy" config --local core.fsmonitor}, "false\n", 'no file monitor of Git ran in that directory';

    for my $name ( sort keys %forward ) {
        like $arguments,                  qr/^--env\n\Q$name\E$/m, "$name is copied by name";
        unlike run_arguments($arguments), qr/\Q$forward{$name}\E/, "$name is not expanded into an argument";
    }
    my @mounts = ( '--tmpfs=/work:exec,size=3g,uid=1000,gid=1000,mode=0755', '--tmpfs=/tmp:exec,size=512m,mode=1777' );
    my $filled = '--volumes-from=' . ( $carrier // 'missing' ) . ':ro';
    is [ sort( run_mounts($arguments)->@* ) ], [ sort @mounts, $filled ],
      'the container mounts only the read-only copy and private scratch filesystems';
    ok !-e $injected, 'an environment value cannot add a host command';

    for my $named ( 'relative candidate.tar.gz', map { "$_/named candidate.tar.gz" } $project, $scratch ) {
        my $archive = write_file( $named =~ m{\A/} ? $named : "$project/$named", "candidate\n" );
        my $mount   = "--mount=type=bind,source=$archive,target=/distribution.tar.gz,readonly";
        local $ENV{TEST_MUTATION_DISTRIBUTION} = $named;
        my ( $exit, $calls ) = run_in_project( 'sh', $launcher, qw(prove -l xt/install) )->@*;
        is $exit, 0, "the launcher accepts the archive $named";
        like $calls, qr{^distribution=/distribution[.]tar[.]gz$}m, 'the archive receives one fixed container path';
        is [ sort grep { !/\A--volumes-from=/ } run_mounts($calls)->@* ], [ sort @mounts, $mount ],
          'and it adds exactly one read-only file mount';
    }
    {
        local $ENV{TEST_MUTATION_DISTRIBUTION} = 'missing candidate.tar.gz';
        is run_in_project( 'sh', $launcher, qw(prove -l xt/install) ), [ 2, q{} ],
          'a missing archive starts no container';
    }
    my $removals = sub ($calls) {
        my ($created) = $calls =~ /^create\n--name\n([\w.-]+)$/m;
        my ($started) = $calls =~ /^run\n--init\n--name\n([\w.-]+)$/m;
        my $removal   = $calls =~ /^run$/m ? "rm\n--force\n" . ( $started // 'unnamed' ) . "\n" : q{};
        return ( $removal, "rm\n--force\n--volumes\n" . ( $created // 'unnamed' ) . "\n" );
    };
    my @reached;
    for my $name (qw(create cp run)) {
        push @reached, $name;
        local $ENV{REFUSED_CALL} = $name;
        my ( $exit, $calls ) = run_in_project( 'sh', $launcher, qw(prove -l xt/discovery) )->@*;
        my $end = join q{}, $removals->($calls);
        isnt $exit,                             0,         "the launcher rejects a failed $name";
        is [ $calls =~ /^(create|cp|run)$/mg ], \@reached, 'and it goes no further';
        like $calls, qr/\n\Q$end\E\z/, 'and it removes each container that it named';
    }
    my %stopped = (
        request => 'a client that Docker has not given a container yet',
        removal => 'a container whose command ignores the request to end',
    );
    for my $event ( sort keys %stopped ) {
        local $ENV{CLIENT_ENDS_AFTER} = $event;
        local $ENV{LAUNCHER_PID}      = "$scratch/launcher-$event";
        my @launch = ( 'sh', '-c', 'echo $$ > "$LAUNCHER_PID"; exec sh "$@"', 'sh', $launcher );
        my ( $exit, $calls ) = run_in_project( @launch, qw(prove -l xt/discovery) )->@*;
        my ( $data, $campaign ) =
          map { "removed=$_" } $calls =~ /^(?:create|run\n--init)\n--name\n([\w.-]+)$/mg;
        my @ends = $event eq 'request' ? ( 'ended', $campaign ) : ( $campaign, 'ended' );
        isnt $exit, 0, "the launcher rejects a run that a signal stopped with $stopped{$event}";
        is [ $calls =~ /^(ended|removed=.+)$/mg ], [ @ends, $data ],
          'and it removes both containers, despite a second signal';
    }

    delete local @ENV{ keys %forward, 'TEST_MUTATION_DISTRIBUTION' };
    ( $launch_status, $arguments ) = run_in_project( 'sh', $launcher, qw(prove -l xt/discovery) )->@*;
    is $launch_status, 0, 'the launcher also accepts absent optional controls';
    unlike $arguments, qr/^--env\n(?:DISCOVERY_|TEST_MUTATION_(?:DISTRIBUTION|REQUIRE))/m,
      'absent controls add no Docker environment option';
};
subtest 'the private campaign launcher copies a checkout whose files and directories changed places' => sub {
    write_file( "$project/$_", "tracked\n" ) for qw(file directory/inside);
    system( @git, 'add', 'file', 'directory' ) == 0                  or die 'stage the tracked places';
    system( @git, 'commit', '-qm', 'Places that change later' ) == 0 or die 'commit the tracked places';
    unlink "$project/$_"       or die "remove $_: $!" for qw(file directory/inside);
    rmdir "$project/directory" or die "remove the directory: $!";
    write_file( "$project/file/inside", "untracked\n" );
    symlink 'file', "$project/directory" or die "link the directory: $!";

    my $copy   = "$scratch/places";
    my @launch = ( 'env', "RECEIVED_COPY=$copy", 'sh', Cwd::abs_path('xt/bin') . '/run-in-private-container' );
    my ($exit) = run_in_project( @launch, qw(prove -l xt/discovery) )->@*;
    is $exit, 0, 'the launcher accepts a directory in the place of a file and a link in the place of a directory';
    is qx{git -C "$copy" ls-files file directory}, "directory\nfile/inside\n", 'the copy records the present files';
    is readlink "$copy/directory",                 'file', 'and it holds the link instead of the former directory';
};
subtest 'the private campaign launcher copies the bytes of a file that Git would convert' => sub {
    my %bytes = ( ends => "one\r\ntwo\r\n", text => "one\r\ntwo\r\n", keyword => "\$Id\$\n" );
    write_file( "$project/.gitattributes", "text text\nkeyword ident\n" );
    write_file( "$project/$_",             $bytes{$_} ) for sort keys %bytes;
    local $ENV{GIT_CONFIG_GLOBAL} = write_file( "$scratch/converting", "[core]\n\tautocrlf = input\n" );

    my $copy   = "$scratch/bytes";
    my @launch = ( 'env', "RECEIVED_COPY=$copy", 'sh', Cwd::abs_path('xt/bin') . '/run-in-private-container' );
    my ($exit) = run_in_project( @launch, qw(prove -l xt/discovery) )->@*;
    is $exit, 0, 'the launcher accepts files that Git would convert';
    my %copied = map { $_ => Test::Mutation::Source::read_bytes("$copy/$_") } keys %bytes;
    is \%copied, \%bytes, 'the copy keeps the line ends and the keyword of the checkout';
};
done_testing;
