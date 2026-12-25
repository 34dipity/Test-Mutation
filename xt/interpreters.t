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
  'sh xt/bin/run-in-quoted-temporary-directory perl -S prove -lr -j3 t/unit t/shim t/assumptions t/contract t/discovery t/e2e xt/release-archive.t',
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
    line=$(printf '%s\t' "$@")
    printf '%s\n' "$line" >> "$CHECK_LOG"
}
case "$1" in
build)
    record "$@"
    case "$*" in
    *"CHECK_PERL=${CHECK_BROKEN:-none} "*)
        until grep -q '^run' "$CHECK_LOG"; do sleep 0.1; done
        exit 4
        ;;
    *' check-driver '*) kind=1 ;;
    *) kind=2 ;;
    esac
    series=$(printf '%s' "$*" | tr -cd 0-9)
    printf 'sha256:%064d\n' "$kind$series"
    ;;
run)
    trap 'record stopped; exit 143' TERM
    mkdir "$CHECK_RUNNING/$$"
    record "$@"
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
    my %logged  = map { $_ => [] } qw(build run running stopped);
    for my $line ( split /\n/, Test::Mutation::Source::read_bytes( $ENV{CHECK_LOG} ) ) {
        my @words = split /\t/, $line;
        push $logged{ $words[0] }->@*, \@words;
    }
    return { status => $status >> 8, output => Test::Mutation::Source::read_bytes($output), %logged };
}

subtest 'every interpreter runs its tests in its own image' => sub {
    my $all = checked();
    is $all->{status}, 0, 'all interpreter checks ran' or diag $all->{output};
    my @cases;
    for my $kind ( sort keys %$interpreters ) {
        my $require = $interpreters->{$kind}{require};
        push @cases, map { [ $kind, $_, $require->{$_} ] } sort keys %$require;
    }
    is [ map { scalar $all->{$_}->@* } qw(build run) ], [ ( scalar @cases ) x 2 ],
      'each series has one image and one run';
    Gate::checked( 'interpreter runs', scalar $all->{run}->@*, at_least => 8 );
    for my $case (@cases) {
        my ( $kind, $version, $require ) = @$case;
        my $base = 'perl' . ( $version =~ s/[.]//gr );
        like $dockerfile, qr/^FROM (?:perl:\Q$version\E\@sha256:[0-9a-f]{64}|\Q$base\E[0-9]+) AS \Q$base\E$/m,
          "the $kind image selects Perl $version";
        my ($build) = grep {
            my %word = map { $_ => 1 } @$_;
            $word{"check-$kind"} && $word{"CHECK_PERL=$base"}
        } $all->{build}->@*;
        ok defined $build, "the $kind image of Perl $version is built" or next;
        is [ grep { /platform/ } @$build ], [], 'the image runs on the processor of the host without emulation';
        my $image = sprintf 'sha256:%064d', ( $kind eq 'driver' ? 1 : 2 ) . $version =~ s/[.]//r;
        my ($run) = grep {
            scalar grep { $_ eq $image }
              @$_
        } $all->{run}->@*;
        ok defined $run, "the $kind tests run on Perl $version" or next;
        my %option = map { $_ => 1 } @$run;
        ok $option{'--init'}, 'the container reaps orphaned test processes as a hosted runner does';
        ok $option{'TEST_MUTATION_CAPTURE_ISOLATED=1'}, 'the container declares its private PID namespace';
        ok $option{"TEST_MUTATION_REQUIRE=$require"},   'the tests require every capability of the series';
        my @command = split q{ }, $interpreters->{$kind}{command};
        is [ @$run[ -@command .. -1 ] ], \@command, 'the container runs the command of the matrix';
    }
    my @together = sort { $a <=> $b } map { $_->[1] } $all->{running}->@*;
    is $together[-1], 2, 'two interpreters run at a time';
    is scalar( () = $all->{output} =~ /^output of [0-9]+$/mg ), scalar @cases,
      'the output of every run reaches the log';
};

subtest 'one interpreter can run alone' => sub {
    local $ENV{CHECK_PARTNERS} = 1;
    my $one = checked( 'driver', '5.42' );
    is $one->{status}, 0, 'the selected check passes' or diag $one->{output};
    my $printed = qr/Checking the driver on Perl 5[.]42\nThe driver tests on Perl 5[.]42 passed\noutput of [0-9]+\n/;
    like $one->{output}, qr/\A$printed\z/, 'the output holds the run and no warning of the launcher';
    is [ map { scalar $one->{$_}->@* } qw(build run) ], [ 1, 1 ], 'only the selected interpreter is built and run';
    ok scalar( grep { $_ eq 'CHECK_PERL=perl542' } map { @$_ } $one->{build}->@* ), 'the image holds the selected Perl';
    my $unknown = checked( 'driver', '5.10' );
    isnt $unknown->{status}, 0,  'a series outside the matrix is refused';
    is $unknown->{build},    [], 'an unknown series builds nothing';
};

subtest 'the matrix rejects a failed interpreter and starts no other one' => sub {
    local $ENV{CHECK_EXIT} = 9;
    my $failed = checked();
    isnt $failed->{status},       0, 'one failing interpreter fails the local gate';
    is scalar $failed->{run}->@*, 2, 'no interpreter starts after the first failure';
    like $failed->{output}, qr/^failed: (?:driver tests on Perl 5[.]3[68](?:, )?){2}$/m,
      'the last line names the failures';
};

subtest 'the matrix rejects a broken image and stops the interpreter that runs' => sub {
    local $ENV{CHECK_BROKEN} = 'perl538';
    my $broken = checked();
    isnt $broken->{status}, 0, 'a failed build fails the local gate';
    like $broken->{output}, qr/^build the driver image for Perl 5[.]38$/m, 'the output names the image';
    is [ map { scalar $broken->{$_}->@* } qw(run stopped) ], [ 1, 1 ], 'no container outlives the gate';
};

subtest 'a stopped matrix stops its containers' => sub {
    local %ENV = ( environment(), CHECK_PARTNERS => 9 );
    my $settled = sub ( $word, $count ) {
        for ( 1 .. 2400 ) {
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
