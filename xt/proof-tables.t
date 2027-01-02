use v5.36;
use Test2::V0;
use Cwd            ();
use File::Basename ();
use File::Copy     ();
use File::Glob     ();
use lib 't/lib', 't/e2e/lib', 'xt/lib';
use BoundedCommandCapture qw(capture_command);
use Fixture               qw(write_file);
use Gate;
use PhysicalPath;
use Test::Mutation::Source;

my %MODULES = (
    'scheduler-model.txt' => [qw(Scheduler SchedulerTable)],
    'verdict-model.txt'   => [qw(VerdictCore VerdictTable)],
);

my $LEAN = <<'SH';
#!/bin/sh
case "$1" in
--run) printf '%s' "$PRINTED_TABLE" && exit "$LEAN_STATUS" ;;
esac
SH

my $DOCKER = <<'SH';
#!/bin/sh
set -eu
case "$1" in
version) echo arm64 ;;
build) echo sha256:image ;;
run)
    until [ "$1" = timeout ]; do
        case "$1" in
        type=bind,source=*) inputs=${1#type=bind,source=} ;;
        esac
        shift
    done
    ls "${inputs%%,*}" >"$HANDED_OVER"
    shift 3
    echo "$@"
    ;;
esac
SH

sub stubbed_run ( $program, $stub, $directory, $command, %environment ) {
    my $tools = PhysicalPath::temporary();
    chmod oct '755', write_file( "$tools/$program", $stub ) or die "make the stub of $program executable: $!";
    return capture_command(
        command      => $command,
        cwd          => $directory,
        environment  => { %ENV, PATH => "$tools:$ENV{PATH}", %environment },
        output_limit => 65_536,
        timeout      => 60,
    );
}

sub checker_run ( $held, $printed, $status, @arguments ) {
    my $inputs  = PhysicalPath::temporary();
    my @modules = map { "$_.lean" } map { @$_ } values %MODULES;
    for my $source ( 'check.pl', '../lib/ProofCounterexampleGate.pm', @modules ) {
        File::Copy::copy( "xt/proofs/$source", $inputs ) or die "copy $source: $!";
    }
    write_file( "$inputs/$_", $held->{$_} // $printed ) for sort keys %MODULES;
    return stubbed_run(
        lean => $LEAN,
        $inputs, [ $^X, 'check.pl', @arguments ],
        TMPDIR        => PhysicalPath::temporary(),
        PRINTED_TABLE => $printed,
        LEAN_STATUS   => $status,
    );
}

subtest 'the proof launcher hands each model with its table to the checker' => sub {
    my $listing  = PhysicalPath::temporary() . '/handed-over';
    my @launcher = ( 'sh', 'xt/bin/check-measurement-proofs', 'verdict-model.txt' );
    my $run      = stubbed_run( docker => $DOCKER, Cwd::getcwd(), \@launcher, HANDED_OVER => $listing );
    is [ $run->@{qw(exit timed_out stdout stderr)} ], [ 0, 0, "perl check.pl verdict-model.txt\n", q{} ],
      'the container runs the checker with the requested table';
    my %handed  = map { $_ => 1 } split /\n/, -f $listing ? Test::Mutation::Source::read_bytes($listing) : q{};
    my @modules = ( 'SchedulerContracts', map { @$_ } values %MODULES );
    ok $handed{$_}, "the container receives $_"
      for sort keys %MODULES, qw(ProofCounterexampleGate.pm check.pl), map { "$_.lean" } @modules;
    ok !$handed{'Rules.lean'}, 'a request for a table reads no rule from a source';
};

subtest 'the proof gate rejects each table that its model does not print' => sub {
    my @tables = sort keys %MODULES;
    is \@tables, [ sort map { File::Basename::basename($_) } File::Glob::bsd_glob('t/unit/fixtures/*-model.txt') ],
      'every table of a model has its modules';
    my $printed = "step 0 a\nstep 1 b\n";
    my $held    = checker_run( {}, $printed, 0 );
    like $held->{stdout}, qr/^Verified \Q$_\E$/m, "the printed $_ is accepted" for @tables;

    my %wrong = (
        'a changed row' => "step 0 a\nstep 1 c\n",
        'a missing row' => "step 0 a\n",
        'an added row'  => "step 0 a\nstep 1 b\nstep 2 c\n",
        'an empty file' => q{},
    );
    for my $table (@tables) {
        my $printer = $MODULES{$table}[-1];
        for my $what ( sort keys %wrong ) {
            my $run = checker_run( { $table => $wrong{$what} }, $printed, 0 );
            like $run->{stderr}, qr/^\Q$table\E differs from the table that $printer prints$/m,
              "$what of $table is refused";
            isnt $run->{exit}, 0, "$what of $table fails the gate";
        }
        my $requested = checker_run( { $table => q{} }, $printed, 0, $table );
        is [ $requested->@{qw(exit stdout stderr)} ], [ 0, $printed, q{} ], "the checker prints $table on request";
    }
    Gate::checked( 'wrong tables', @tables * keys %wrong, at_least => 8 );
    like checker_run( {}, $printed, 1 )->{stderr}, qr/^\w+ printed no complete table/m,
      'a model that fails while it prints is refused';
    is checker_run( {}, $printed, 0, 'another.txt' )->{stderr}, "usage: check.pl [@{[ join q{ | }, @tables ]}]\n",
      'the checker knows each table by its name';
};

done_testing;
