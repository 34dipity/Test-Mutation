package PlainTests;
use v5.36;
use File::Path            ();
use List::Util            ();
use Time::HiRes           ();
use BoundedCommandCapture qw(capture_command);
use RealWorld;
use VerdictCheck;
use Workers;

my $OUTPUT_LIMIT    = 16 * 1024 * 1024;
my $CONTROL_SECONDS = 600;
my $SPARE_SECONDS   = 30;
my $SLOWDOWN        = 10;
my $FAILED_TEST     = qr/^[#]\s+Failed test\b/m;

sub _slurp ($path) {
    open my $handle, '<:raw', $path or die "cannot read $path: $!\n";
    my $bytes = do { local $/ = undef; readline $handle };
    close $handle or die "cannot close $path: $!\n";
    return $bytes;
}

sub _spew ( $path, $bytes ) {
    chmod oct '644', $path or die "cannot make $path writable: $!\n";
    open my $handle, '>:raw', $path or die "cannot write $path: $!\n";
    print {$handle} $bytes or die "cannot write $path: $!\n";
    close $handle          or die "cannot close $path: $!\n";
    return;
}

sub _in_a_copy ( $tree, $place, $code ) {
    File::Path::make_path($place);
    system( 'cp', '-pR', $tree, "$place/tree" ) == 0 or die "cannot copy $tree\n";
    my $answer = $code->("$place/tree");
    File::Path::remove_tree($place);
    return $answer;
}

sub _answer ( $tree, $command, $seconds ) {
    my $started = Time::HiRes::time();
    my $result  = capture_command(
        command      => $command,
        cwd          => $tree,
        environment  => {%ENV},
        output_limit => $OUTPUT_LIMIT,
        timeout      => $seconds,
    );
    die join( "\n", $result->{cleanup_errors}->@* ) . "\n" if $result->{cleanup_errors}->@*;
    my $printed = $result->{stdout} . $result->{stderr};
    my $summary = RealWorld::harness($printed) || {};
    my $signal  = $result->{signal};
    my $stopped = $result->{timed_out} || $result->{overflowed};
    my $failed  = $stopped && $result->{stderr} =~ $FAILED_TEST;
    return {
        exit     => $signal  ? 128 + $signal : $result->{exit},
        limit    => $stopped ? 1             : 0,
        reported => $failed  ? 1             : 0,
        seconds  => Time::HiRes::time() - $started,
        files    => $summary->{files},
        failing  => RealWorld::failing_files($printed),
    };
}

sub _answer_after_build ( $tree, $build, $command, $seconds ) {
    for my $step ( $build->@* ) {
        my $built = _answer( $tree, $step, $CONTROL_SECONDS );
        return { $built->%*, limit => 0 } if $built->{exit} || $built->{limit};
    }
    return _answer( $tree, $command, $seconds );
}

sub _put_mutant ( $tree, $mutant ) {
    my $path  = "$tree/$mutant->{file}";
    my $bytes = VerdictCheck::bytes_with_mutant( _slurp($path), $mutant );
    return 0 if !defined $bytes;
    _spew( $path, $bytes );
    return 1;
}

sub verdicts (%arg) {
    my ( $tree, $place, $jobs ) = @arg{qw(tree place jobs)};
    my $build   = $arg{build}         || [];
    my $spare   = $arg{spare_seconds} || $SPARE_SECONDS;
    my @mutants = grep { defined VerdictCheck::tests_to_ask($_) } $arg{mutants}->@*;
    my @tests   = List::Util::uniq( map { VerdictCheck::tests_to_ask($_) } @mutants );
    my %command = map { $_ => VerdictCheck::command_for( $_, $arg{command} ) } @tests;

    my $without = sub ( $tests, $worker ) {
        return _in_a_copy( $tree, "$place/$worker",
            sub ($copy) { _answer_after_build( $copy, $build, $command{$tests}, $CONTROL_SECONDS ) } );
    };
    my ( %control, %answer );
    @control{@tests} = Workers::results( \@tests, $jobs, $without )->@*;

    my $with = sub ( $mutant, $worker ) {
        my $tests   = VerdictCheck::tests_to_ask($mutant);
        my $seconds = $spare + $SLOWDOWN * $control{$tests}{seconds};
        return _in_a_copy(
            $tree,
            "$place/$worker",
            sub ($copy) {
                return { misplaced => 1 } if !_put_mutant( $copy, $mutant );
                return _answer_after_build( $copy, $build, $command{$tests}, $seconds );
            }
        );
    };
    @answer{ map { $_->{id} } @mutants } = Workers::results( \@mutants, $jobs, $with )->@*;
    return { controls => \%control, answers => \%answer };
}

1;
