package VerdictCheck;
use v5.36;
use List::Util ();

my $EVERY_TEST = 'every test';

my $NO_ANSWER       = 'the tests give no answer about a mutant';
my $OTHER_CODE      = 'the file holds other code at the place of a mutant';
my $FAILING_CONTROL = 'a test that answers for a mutant fails without it';
my $FALSE_KILL      = 'the test that killed a mutant passes with it';
my $MISSED_KILL     = 'a test fails with a mutant that no test detected';
my $FALSE_TIMEOUT   = 'every test passes with a mutant that timed out';

my %CLAIM = (
    Killed  => { agrees => { fail => 1 }, opposite => $FALSE_KILL },
    Timeout => { agrees => { fail => 1, hang => 1 }, opposite => $FALSE_TIMEOUT },
    map { $_ => { agrees => { pass => 1 }, opposite => $MISSED_KILL } } qw(Survived NoCoverage Ignored),
);

sub kinds () {
    return ( $FALSE_KILL, $MISSED_KILL, $FALSE_TIMEOUT, $NO_ANSWER, $OTHER_CODE, $FAILING_CONTROL );
}

sub tests_to_ask ($mutant) {
    return if !$CLAIM{ $mutant->{status} };
    return $mutant->{status} eq 'Killed' ? $mutant->{killed_by} : $EVERY_TEST;
}

sub command_for ( $tests, $command ) {
    return $command if $tests eq $EVERY_TEST;

    die "a test command takes no file named $tests\n" if $tests !~ m{\A[\w./-]+\z};
    return [ $command->@*, "TEST_FILES=$tests" ] if $command->[0] eq 'make';
    return [ $command->@[ 0 .. $command->$#* - 1 ], $tests ];
}

sub bytes_with_mutant ( $bytes, $mutant ) {
    my $text    = $bytes;
    my $is_utf8 = utf8::decode($text);
    my @lines   = split /^/, $text;
    my ( $line, $column, $original ) = $mutant->@{qw(line column original)};
    return if $line > @lines;
    my $start = List::Util::sum0( map { length } @lines[ 0 .. $line - 2 ] ) + $column - 1;
    return if substr( $text, $start, length $original ) ne $original;
    substr $text, $start, length $original, $mutant->{replacement};
    utf8::encode($text) if $is_utf8;
    return $text;
}

sub _outcome ( $answer, $expected_files ) {
    return $answer->{reported} ? 'fail' : 'hang' if $answer->{limit};

    return 'none' if !$expected_files || ( $answer->{files} || 0 ) != $expected_files;
    return $answer->{exit} ? 'fail' : 'pass';
}

sub _contradiction ( $claim, $control, $answer ) {
    return $NO_ANSWER       if !$control || !$answer;
    return $OTHER_CODE      if $answer->{misplaced};
    return $FAILING_CONTROL if _outcome( $control, $control->{files} ) ne 'pass';
    my $outcome = _outcome( $answer, $control->{files} );
    return if $claim->{agrees}{$outcome};
    return $outcome eq 'pass' || $outcome eq 'fail' ? $claim->{opposite} : $NO_ANSWER;
}

sub disputes ( $mutants, $verdicts ) {
    my ( $controls, $answers ) = map { $verdicts->{$_} || {} } qw(controls answers);
    my @disputes;
    for my $mutant ( $mutants->@* ) {
        my $claim   = $CLAIM{ $mutant->{status} } or next;
        my $tests   = tests_to_ask($mutant);
        my $control = defined $tests ? $controls->{$tests} : undef;
        my $answer  = $answers->{ $mutant->{id} };
        my $kind    = _contradiction( $claim, $control, $answer );
        push @disputes, { kind => $kind, mutant => $mutant, answer => $answer } if defined $kind;
    }
    return \@disputes;
}

1;
