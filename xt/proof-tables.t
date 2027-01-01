use v5.36;
use Test2::V0;
use File::Basename ();
use File::Copy     ();
use lib 't/lib', 't/e2e/lib', 'xt/lib';
use BoundedCommandCapture qw(capture_command);
use Fixture               qw(write_file);
use Gate;
use PhysicalPath;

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

subtest 'the proof gate rejects each table that its model does not print' => sub {
    my @tables = sort keys %MODULES;
    is \@tables, [ sort map { File::Basename::basename($_) } glob 't/unit/fixtures/*-model.txt' ],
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
