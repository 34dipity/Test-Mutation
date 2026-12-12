use v5.36;
use Test2::V0;
use File::Temp ();
use lib 't/e2e/lib', 't/lib';
use Fixture qw(write_file);
use Test::Mutation::Runner;
use Test::Mutation::Settings;
use Test::Mutation::Store;

my $use_number = "use Test::More tests => 1;\nuse Number;\nmy \$number = Number::next_number(2);\n";
my $weak       = $use_number . "pass 'the call completed';\n";
my $strong     = $use_number . "is \$number, 3, 'the next number';\n";
my $module     = "package Number;\nsub next_number { return \$_[0] + 1 }\n1;\n";

sub project (%tests) {
    my $root = File::Temp::tempdir( CLEANUP => 1 );
    write_file( "$root/lib/Number.pm", $module );
    write_file( "$root/$_",            $tests{$_} ) for sort keys %tests;
    return $root;
}

sub config ( $root, %settings ) {
    return Test::Mutation::Settings::of_call( { root => $root, jobs => 1, equivalence => 0, %settings } );
}

# A comment after the last mutated site changes the key of every mutant and keeps their identifiers.
sub change_module ($root) {
    write_file( "$root/lib/Number.pm", $module . "# changed\n" );
    return;
}

# A comment line before the first mutated site gives every mutant another identifier and keeps the text of its line.
sub move_module ( $root, $source = $module ) {
    write_file( "$root/lib/Number.pm", $source =~ s/\n/\n# moved\n/r );
    return;
}

sub arithmetic_ids ($config) {
    return map { $_->id } grep { $_->original eq '+' } Test::Mutation::Runner::analyze($config)->{mutants}->@*;
}

sub arithmetic_id ($config) {
    my ($id) = arithmetic_ids($config);
    return $id;
}

sub entry ( $result, $id ) {
    my ($match) = grep { $_->{mutant}->id eq $id } $result->entries->@*;
    return $match;
}

sub measure ($config) {
    return Test::Mutation::Runner::run( $config, sub { } );
}

sub trial_counts ($result) {
    return [ $result->stats->@{qw(trials trial_kills tests_ahead)} ];
}

sub verdicts ($result) {
    return { map { ( $_->{mutant}->id => [ $_->@{qw(status by)} ] ) } $result->entries->@* };
}

my $settled = qr/\A(?:Killed|Survived|NoCoverage)\z/;

subtest 'a cached run tries the recorded detector of a changed module first' => sub {
    my $root   = project( 't/a.t' => $weak, 't/z.t' => $strong );
    my $config = config($root);
    my $id     = arithmetic_id($config);
    my $first  = measure($config);
    is [ entry( $first, $id )->@{qw(status by tests_run)} ], [ 'Killed', 't/z.t', 2 ],
      'the first run measures the covering tests in order';
    is trial_counts($first), [ 0, 0, 0 ], 'an empty store names no detector';
    my $killed = grep { $_->{status} eq 'Killed' && $_->{by} eq 't/z.t' } $first->entries->@*;

    change_module($root);
    my $tried = measure($config);
    is $tried->reused, 0, 'the change leaves no verdict to reuse';
    is [ entry( $tried, $id )->@{qw(status by tests_run)} ], [ 'Killed', 't/z.t', 1 ],
      'only the recorded detector ran on the mutant';
    is entry( $tried, $id )->{covered_by}, [qw(t/a.t t/z.t)], 'the report keeps every covering test';
    is trial_counts($tried), [ $killed, $killed, $killed ],
      'the report counts each trial, each kill, and the test ahead of each detector';
    is verdicts($tried), verdicts($first), 'the trials keep every status and detector';

    my $measured = grep { $_->{status} =~ $settled } $tried->entries->@*;
    my $third    = measure($config);
    is $third->reused,       $measured,   'a run with trials reuses the trial verdicts';
    is trial_counts($third), [ 0, 0, 0 ], 'a reused verdict needs no trial';

    my $off = measure( config( $root, detector_trials => 0 ) );
    is $off->reused, $measured - $killed, 'a run without trials measures each trial verdict again';
    is [ entry( $off, $id )->@{qw(status by tests_run)} ], [ 'Killed', 't/z.t', 2 ],
      'the run without trials measures the covering tests in order';
    is trial_counts($off), [ 0, 0, 0 ], 'the run without trials tries no detector';

    my $again = measure( config( $root, detector_trials => 0 ) );
    is $again->reused, $measured, 'the normal verdicts serve a later run without trials';
    my $on = measure($config);
    is $on->reused, $measured, 'and a later run with trials';
};

subtest 'a trial that leaves the mutant alive starts the normal order' => sub {
    my $root   = project( 't/a.t' => $weak, 't/m.t' => $strong, 't/z.t' => $strong );
    my $config = config($root);
    my $id     = arithmetic_id($config);
    is entry( measure($config), $id )->{by}, 't/m.t', 'the middle test detects the mutant first';

    write_file( "$root/t/m.t", $weak );
    my $result = measure($config);
    is [ entry( $result, $id )->@{qw(status by tests_run)} ], [ 'Killed', 't/z.t', 3 ],
      'the normal order runs every covering test once more';
    is [ map { $_->{test} } entry( $result, $id )->{observations}[0]->@* ], [qw(t/a.t t/m.t t/z.t)],
      'the failed trial supplies no observation';
    my ( $trials, $kills ) = trial_counts($result)->@*;
    ok $trials >= 1, 'the recorded detector was tried';
    is $kills, 0, 'no trial killed a mutant';
    ok $result->stats->{verifications} >= $trials, 'each failed trial counts as verification work';
};

subtest 'trials stay off where the run reads no recorded detector' => sub {
    my $root   = project( 't/a.t' => $weak, 't/z.t' => $strong );
    my $config = config($root);
    my $id     = arithmetic_id($config);
    measure($config);
    change_module($root);
    my $named = measure( config( $root, mutant => [$id] ) );
    is [ map { $_->{test} } entry( $named, $id )->{observations}[0]->@* ], [qw(t/a.t t/z.t)],
      'a named mutant runs its covering tests in order';
    is trial_counts($named), [ 0, 0, 0 ], 'a named mutant reads no store';

    my $uncached = measure( config( $root, cache => 0 ) );
    is trial_counts($uncached), [ 0, 0, 0 ], 'a run without the cache tries no detector';
};

subtest 'a cached run finds the detector of a mutant that an earlier line moved' => sub {
    my $root   = project( 't/a.t' => $weak, 't/z.t' => $strong );
    my $config = config($root);
    my $before = arithmetic_id($config);
    my $first  = measure($config);
    my $killed = grep { $_->{status} eq 'Killed' && $_->{by} eq 't/z.t' } $first->entries->@*;

    move_module($root);
    my $id = arithmetic_id($config);
    isnt $id, $before, 'the edit gives the mutant another identifier';
    my $moved = measure($config);
    is [ entry( $moved, $id )->@{qw(status by tests_run)} ], [ 'Killed', 't/z.t', 1 ],
      'only the detector of the moved site ran on the mutant';
    is trial_counts($moved), [ $killed, $killed, $killed ], 'each moved mutant with a stored detector had one trial';
    is verdicts($moved), verdicts( measure( config( $root, cache => 0 ) ) ),
      'the trials of the moved mutants agree with a fresh measurement';
};

subtest 'a stored verdict without a site gives no trial' => sub {
    my $root   = project( 't/a.t' => $weak, 't/z.t' => $strong );
    my $config = config($root);
    measure($config);
    my $db = Test::Mutation::Store::database( Test::Mutation::Store::path($config) );
    $db->do(q{UPDATE verdict SET data = json_remove(data, '$.site')});
    $db->disconnect;
    move_module($root);
    my $moved;
    is warnings { $moved = measure($config) }, [], 'the verdicts without a site raise no warning';
    is trial_counts($moved), [ 0, 0, 0 ],          'a moved mutant finds no detector without the site of its verdict';
};

subtest 'a site that names two detectors gives no trial' => sub {
    my $twins = "package Number;\nsub next_number {\n    return \$_[0] + 1;\n}\n"
      . "sub other_number {\n    return \$_[0] + 1;\n}\n1;\n";
    my $calls = "use Test::More tests => 1;\nuse Number;\n";
    my $root  = project(
        't/a.t' => $calls . "Number::next_number(2); Number::other_number(2);\npass 'the calls completed';\n",
        't/b.t' => $calls . "Number::other_number(2);\nis Number::next_number(2), 3, 'the next number';\n",
        't/c.t' => $calls . "Number::next_number(2);\nis Number::other_number(2), 3, 'the other number';\n",
    );
    write_file( "$root/lib/Number.pm", $twins );
    my $config = config($root);
    is [ map { $_->{by} } map { entry( measure($config), $_ ) } arithmetic_ids($config) ], [qw(t/b.t t/c.t)],
      'each copy of the line has its own detector';

    move_module( $root, $twins );
    my $moved = measure($config);
    is [ map { [ $_->@{qw(by tests_run)} ] } map { entry( $moved, $_ ) } arithmetic_ids($config) ],
      [ [ 't/b.t', 2 ], [ 't/c.t', 3 ] ], 'both copies run their covering tests in order';
    is [ map { $_->{tests_run} } grep { $_->{mutant}->mutator eq 'sub-body' } $moved->entries->@* ], [ 1, 1 ],
      'each subroutine body, whose lines name its subroutine, ran its own detector alone';
    is [ trial_counts($moved)->@[ 0, 1 ] ], [ 2, 2 ], 'only the two subroutine bodies had trials';
};

subtest 'a survivor tries a new or changed covering test first' => sub {
    my $changed = project( 't/a.t' => $weak, 't/m.t' => $weak, 't/z.t' => $weak );
    my $config  = config($changed);
    my $id      = arithmetic_id($config);
    is entry( measure($config), $id )->{status}, 'Survived', 'the weak tests leave the mutant alive';
    write_file( "$changed/t/m.t", $strong );
    my $tried = measure($config);
    is [ entry( $tried, $id )->@{qw(status by tests_run)} ], [ 'Killed', 't/m.t', 1 ],
      'the changed test ran first and detected the mutant';
    ok $tried->stats->{trial_kills} >= 1, 'the report counts the trial that detected the survivor';
    is verdicts($tried), verdicts( measure( config( $changed, cache => 0 ) ) ),
      'the trial agrees with a fresh measurement';

    my $added  = project( 't/a.t' => $weak, 't/b.t' => $weak );
    my $first  = config($added);
    my $before = arithmetic_id($first);
    is entry( measure($first), $before )->{status}, 'Survived', 'the first tests leave the mutant alive';
    write_file( "$added/t/c.t", $strong );
    my $new = measure($first);
    is [ entry( $new, $before )->@{qw(status by tests_run)} ], [ 'Killed', 't/c.t', 1 ],
      'the new test ran first and detected the mutant';
    is verdicts($new), verdicts( measure( config( $added, cache => 0 ) ) ),
      'the trial of the new test agrees with a fresh measurement';
};

subtest 'runs with and without trials agree on every status' => sub {
    my $root   = project( 't/a.t' => $weak, 't/m.t' => $weak, 't/z.t' => $strong );
    my $config = config($root);
    measure($config);
    change_module($root);
    my $tried = measure($config);
    ok $tried->stats->{trials} > 0, 'the cached run tried recorded detectors';
    my $fresh = measure( config( $root, cache => 0 ) );
    is verdicts($tried), verdicts($fresh), 'the statuses and detectors equal a fresh measurement';
};

done_testing;
