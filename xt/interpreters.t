use v5.36;
use Test2::V0;
use Time::HiRes ();
use TOML::Tiny  ();
use lib 't/lib', 't/e2e/lib', 'xt/lib';
use PhysicalPath;
use Fixture qw(write_file);
use Gate;
use TaskGraph              ();
use Test::Mutation::Source ();

my $interpreters = TOML::Tiny::from_toml( Test::Mutation::Source::read_bytes('xt/interpreters.toml') );
my $dockerfile   = Test::Mutation::Source::read_bytes('xt/realworld/Dockerfile');
my $CHECK        = 'xt/bin/check-interpreters';

is TaskGraph::tasks()->{'check-interpreters'}{run}, "perl $CHECK", 'one task runs the whole matrix';
is $interpreters->{driver}{command},
  'sh xt/bin/run-in-quoted-temporary-directory perl -S prove -lr -j2 t/unit t/shim t/assumptions t/contract t/discovery t/e2e xt/release-archive.t',
  'the driver tests run under a quoted temporary directory';
is $interpreters->{shim}{command}, 'sh xt/bin/run-in-quoted-temporary-directory prove -l t/shim',
  'the shim tests run under a quoted temporary directory on every old series';
is [ sort keys $interpreters->{driver}{require}->%* ], [qw(5.36 5.38 5.40 5.42)], 'the driver series';
is [ sort keys $interpreters->{shim}{require}->%* ],   [qw(5.10 5.14 5.18 5.26)], 'the shim series';

my $scratch = PhysicalPath::temporary();
my $docker  = write_file( "$scratch/bin/docker", <<'SH' );
#!/bin/sh
set -eu
record() {
    { printf '%s\t' "$@"; printf '\n'; } >> "$CHECK_LOG"
}
case "$1" in
build)
    record "$@"
    case "$*" in
    *' check-driver '*) kind=1 ;;
    *) kind=2 ;;
    esac
    series=$(printf '%s' "$*" | tr -cd 0-9)
    printf 'sha256:%064d\n' "$kind$series"
    ;;
run)
    mkdir "$CHECK_RUNNING/$$"
    record "$@"
    trap 'record stopped; exit 143' TERM
    waited=0
    while [ ! -e "$CHECK_RUNNING.paired" ] && [ "$waited" -lt 100 ]; do
        set -- "$CHECK_RUNNING"/*
        if [ "$#" -ge "${CHECK_PARTNERS:-2}" ]; then break; fi
        waited=$((waited + 1))
        sleep 0.1
    done
    : > "$CHECK_RUNNING.paired"
    sleep 0.3
    set -- "$CHECK_RUNNING"/*
    record running "$#"
    rmdir "$CHECK_RUNNING/$$"
    echo "output of $$"
    exit "${CHECK_EXIT:-0}"
    ;;
*) exit 2 ;;
esac
SH
chmod oct '755', $docker or die "make the test Docker executable: $!";

sub environment () {
    my $directory = PhysicalPath::temporary();
    mkdir "$directory/running" or die "make the directory of running tests: $!";
    my $log = write_file( "$directory/commands", q{} );
    return ( %ENV, PATH => "$scratch/bin:$ENV{PATH}", CHECK_LOG => $log, CHECK_RUNNING => "$directory/running" );
}

sub checked (@arguments) {
    local %ENV = environment();
    my $output  = "$ENV{CHECK_LOG}.output";
    my $program = 'log=$1; shift; "$@" > "$log" 2>&1';
    my $status  = system 'sh', '-c', $program, 'check', $output, $^X, $CHECK, @arguments;
    my %logged  = map { $_ => [] } qw(build run running);
    for my $line ( split /\n/, Test::Mutation::Source::read_bytes( $ENV{CHECK_LOG} ) ) {
        my @words = split /\t/, $line;
        push $logged{ $words[0] }->@*, \@words;
    }
    return { status => $status >> 8, output => Test::Mutation::Source::read_bytes($output), %logged };
}

subtest 'a failed interpreter stops the matrix' => sub {
    local $ENV{CHECK_EXIT} = 9;
    my $failed = checked();
    isnt $failed->{status},       0, 'one failing interpreter fails the local gate';
    is scalar $failed->{run}->@*, 2, 'no interpreter starts after the first failure';
    like $failed->{output}, qr/^failed: (?:driver tests on Perl 5[.]3[68](?:, )?){2}$/m,
      'the last line names the failures';
};

subtest 'a stopped matrix stops its containers' => sub {
    local %ENV = ( environment(), CHECK_PARTNERS => 9 );
    my $settled = sub ( $word, $count ) {
        for ( 1 .. 200 ) {
            my @lines = split /\n/, Test::Mutation::Source::read_bytes( $ENV{CHECK_LOG} );
            return 1 if $count <= grep { /\A$word\t/ } @lines;
            Time::HiRes::sleep(0.05);
        }
        return 0;
    };
    my $pid = fork // die "start the matrix: $!";
    if ( !$pid ) {
        open STDOUT, '>',  "$ENV{CHECK_LOG}.output" or die "open the output: $!";
        open STDERR, '>&', \*STDOUT                 or die "join the error output: $!";
        exec $^X, $CHECK or die "start the matrix: $!";
    }
    ok $settled->( 'run', 2 ), 'two containers run before the signal';
    kill TERM => $pid;
    waitpid $pid, 0;
    isnt $?, 0, 'the stopped matrix fails';
    ok $settled->( 'stopped', 2 ), 'both containers receive the signal';
};
done_testing;
