use v5.36;
use Test2::V0;
use TOML::Tiny ();
use lib 't/lib';
use Gate;
use Library;

# A test file that no task runs checks nothing.

# A wrapper runs the command that follows it, so the prove command of a task may stand behind several wrappers.
my $WRAPPERS = join q{|},
  qw(measure-self-in-container check-capture-isolation run-in-private-container run-in-quoted-temporary-directory);

# The prove commands of a list of shell commands, each as its paths and whether it walks into directories.
sub proves (@commands) {
    my @proves;
    for my $command (@commands) {
        my $invocation = $command =~ s{\A(?:sh xt/bin/(?:$WRAPPERS)\s+)+}{}r;
        my ( $program, @words ) = split q{ }, $invocation =~ s/\Aperl\s+-S\s+//r;
        next if !defined $program || $program ne 'prove';
        my @switches = grep { /\A-/ } @words;
        push @proves,
          {
            paths     => [ grep { !/\A-/ } @words ],
            recursive => ( grep { /\A-[[:alpha:]]*r|\A--recurse\z/ } @switches ) ? 1 : 0
          };
    }
    return \@proves;
}

sub reached ( $proves, $file ) {
    for my $prove ( $proves->@* ) {
        for my $path ( $prove->{paths}->@* ) {
            return 1 if $path eq $file;
            my ($below) = $file =~ m{\A\Q$path\E/(.*)\z} or next;
            return 1 if $prove->{recursive} || $below !~ m{/};
        }
    }
    return 0;
}

sub driver_isolation_overlap ( $driver, $isolated ) {
    return [ grep { reached( $driver, $_ ) } @$isolated ];
}

# The commands of a task and of every task it depends on.
sub commands ( $tasks, $name, $seen = {} ) {
    return if $seen->{$name}++;
    my $task     = $tasks->{$name} or die "no task is named $name\n";
    my $run      = $task->{run};
    my @commands = map { commands( $tasks, $_, $seen ) } @{ $task->{depends} || [] };
    for my $command ( ref $run ? @$run : defined $run ? ($run) : () ) {
        my ($nested) = $command =~ /\Amise run ([\w-]+)\z/;
        push @commands, defined $nested ? commands( $tasks, $nested, $seen ) : $command;
    }
    return @commands;
}

sub slurp ($path) {
    open my $handle, '<:encoding(UTF-8)', $path or die "read $path: $!";
    my $text = do { local $/ = undef; readline $handle };
    close $handle or die "close $path: $!";
    return $text;
}

subtest 'the gate rejects a test file that no command reaches' => sub {
    my $proves =
      proves( 'prove -lr t/unit t/assumptions', 'prove -l xt', 'perl -Ilib bin/mutation', 'prove -l xt/corpus/a.t' );
    is $proves,
      [
        { paths => [ 't/unit', 't/assumptions' ], recursive => 1 },
        { paths => ['xt'],                        recursive => 0 },
        { paths => ['xt/corpus/a.t'],             recursive => 0 },
      ],
      'the prove commands with their paths';
    is [ map { reached( $proves, $_ ) }
          qw(t/unit/a.t t/unit/deep/a.t t/assumptions/a.t xt/a.t xt/corpus/a.t xt/corpus/b.t xt/deep/a.t t/e2e/a.t) ],
      [ 1, 1, 1, 1, 1, 0, 0, 0 ],
      'a recursive command walks down, another one reads its own directory, and a named file counts';
    is reached( proves('prove --recurse t'),   't/e2e/a.t' ),  1, 'the long switch walks down too';
    is reached( proves('prove -l txt'),        't/a.t' ),      0, 'a path that only starts alike reaches nothing';
    is reached( proves('perl -S prove -lr t'), 't/unit/a.t' ), 1, 'the selected Perl runs prove';
    is proves('sh xt/bin/check-capture-isolation prove -l t/isolation'),
      [ { paths => ['t/isolation'], recursive => 0 } ],
      'the private PID namespace wrapper exposes the tests that it runs';
    is proves('sh xt/bin/run-in-private-container prove -l t/e2e'),
      [ { paths => ['t/e2e'], recursive => 0 } ],
      'the macOS containment wrapper exposes the tests that it runs';
    is proves('sh xt/bin/run-in-private-container sh xt/bin/run-in-quoted-temporary-directory prove -l t/e2e'),
      [ { paths => ['t/e2e'], recursive => 0 } ],
      'nested wrappers expose the tests that they run';
    is proves('sh xt/bin/run-in-quoted-temporary-directory perl -S prove -lr -j3 t/unit'),
      [ { paths => ['t/unit'], recursive => 1 } ],
      'the command of another interpreter exposes the tests that it runs';
    is proves('perl -S cpm install prove'), [], 'another program cannot claim test coverage';

    my %tasks = (
        check => { depends => [ 'test', 'gate' ] },
        test  => { run     => 'prove -lr t/unit' },
        gate  => { run     => [ 'prove -l xt', 'prove -l xt/corpus' ], depends => ['test'] },
    );
    is [ commands( \%tasks, 'check' ) ], [ 'prove -lr t/unit', 'prove -l xt', 'prove -l xt/corpus' ],
      'the commands of a task and of the tasks it depends on, each once';
    $tasks{'release-gate'} = { run => [ 'mise run check', 'mise run discovery', 'mise run check' ] };
    $tasks{discovery}      = { run => 'prove -l xt/discovery' };
    is [ commands( \%tasks, 'release-gate' ) ],
      [ 'prove -lr t/unit', 'prove -l xt', 'prove -l xt/corpus', 'prove -l xt/discovery' ],
      'a release reaches exactly the commands of its invoked tasks';
    $tasks{'release-gate'}{run} = ['mise run absent'];
    like dies { commands( \%tasks, 'release-gate' ) }, qr/no task is named absent/,
      'a missing nested task cannot claim test coverage';
    like dies { commands( \%tasks, 'chek' ) }, qr/\Ano task is named chek/, 'an unknown task is refused';
};

my ( $data, $error ) = TOML::Tiny::from_toml( slurp('mise.toml') );
die "mise.toml: $error\n" if !defined $data;
my $tasks = $data->{tasks};

# The release gate adds the campaigns that take minutes.
# The runs on real distributions need a container, so a task of their own belongs to the release gate.
my $HEAVY    = qr{\Axt/(?:install|mutants|release|realworld)/};
my $fast     = proves( commands( $tasks, 'check' ) );
my $release  = proves( commands( $tasks, 'release-gate' ) );
my $isolated = proves( commands( $tasks, 'capture-isolation' ) );

my @local    = commands( $tasks, 'check' );
my $author   = $tasks->{'test-release-tools'} || {};
my @proposal = slurp('.github/workflows/release-please.yml') =~ /^ +node-version: '([0-9]+[.][0-9]+[.][0-9]+)'$/mg;
is scalar @proposal, 1, 'the proposal workflow pins one Node.js release';
is $author->{tools}, { node => $proposal[0], rust => match(qr/\A[0-9]+[.][0-9]+[.][0-9]+\z/) },
  'the author tests select the Node.js release of the proposal workflow and an exact Rust release';
my ($proposals) = grep { /npm ci / } @local;
like $proposals, qr/npm ci --ignore-scripts --no-audit --no-fund/,
  'the proposal tests use the lockfile without running install hooks';
like $proposals, qr/npm test --prefix xt\/release-please/, 'the proposal tests exercise the working copy';
ok scalar grep( { $_ eq 'python3 -I xt/release-publish/test_pause.py' } @local ),
  'the local gate exercises the PAUSE adapter';
ok reached( $fast, 'xt/release-publish/draft.t' ),       'the fast gate exercises draft recovery';
ok reached( $fast, 'xt/release-publish/credentials.t' ), 'the fast gate exercises credential transport';

my $driver         = proves( TOML::Tiny::from_toml( slurp('xt/interpreters.toml') )->{driver}{command} );
my @tests          = grep { !m{\At/(?:fixtures|corpus)/} } map { Library::tests($_)->@* } 't', 'xt';
my @heavy          = grep { $_ =~ $HEAVY } @tests;
my @isolated_tests = grep { reached( $isolated, $_ ) } @tests;
is \@isolated_tests, ['t/isolation/bounded-process-capture.t'],
  'only the process-group safety test requires a private PID namespace';
is driver_isolation_overlap( $driver, \@isolated_tests ), [],
  'the hosted interpreter driver never reaches a private-namespace safety test';

# The safety test cannot run in a hosted interpreter process because a regression could signal unrelated processes.
my @found = (
    ( map { "$_ is in no task of the fast gate" } grep { !reached( $fast, $_ ) } grep { $_ !~ $HEAVY } @tests ),
    ( map { "$_ is in no task of the release gate" } grep { !reached( $release, $_ ) } @heavy ),
    (
        map  { "$_ is not in the driver job" }
        grep { !reached( $isolated, $_ ) }
        grep { !reached( $driver,   $_ ) } grep { m{\At/} } @tests
    ),
);
is \@found, [], 'every test belongs to a task, and every non-isolated tool test runs on the other interpreters';
Gate::checked( 'test files',                             scalar @tests,        at_least => 60 );
Gate::checked( 'commands of the fast gate',              scalar $fast->@*,     at_least => 4 );
Gate::checked( 'commands of the driver job',             scalar $driver->@*,   at_least => 1 );
Gate::checked( 'commands of the private namespace gate', scalar $isolated->@*, at_least => 1 );
Gate::checked( 'tests of the release gate',              scalar @heavy,        at_least => 3 );

done_testing;
