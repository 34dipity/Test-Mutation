use v5.36;
use Test2::V0;
use Digest::SHA ();
use lib 't/lib';
use Raised;
use Test::Mutation::Merge;
use Test::Mutation::Mutant;
use Test::Mutation::Report::Json;
use Test::Mutation::Result;
use Test::Mutation::Status;
use Test::Mutation::Verdict;

sub inventory ($count) {
    my @ids = map { sprintf '%012d', $_ } 1 .. $count;
    return { mutants => $count, digest => Digest::SHA::sha256_hex( join "\n", @ids ) };
}

my $digest = inventory(6)->{digest};

sub entry ( $number, $status ) {
    my $mutant = Test::Mutation::Mutant->new(
        id          => sprintf( '%012d', $number ),
        path        => $number > 4 ? 'lib/B.pm' : 'lib/A.pm',
        mutator     => 'arithmetic',
        start       => $number,
        end         => $number + 1,
        original    => q{+},
        replacement => q{-},
        description => 'replaced + with -',
        from        => [ 1, $number + 1 ],
        to          => [ 1, $number + 2 ],
        scope       => [ 1, 1 ],
    );
    return {
        mutant     => $mutant,
        status     => $status,
        reason     => Test::Mutation::Status::of($status)->reasons->[0],
        detail     => undef,
        by         => undef,
        covered_by => [],
        tests_run  => 0,
        duration   => 0
    };
}

sub part ( $shard, $entries, %fields ) {
    return Test::Mutation::Result->new(
        root               => '/project',
        sources            => { map { $_->{mutant}->path => "1 + 2 + 3 + 4 + 5;\n" } $entries->@* },
        tests              => [ { name => 't/a.t', duration => 0.5 } ],
        entries            => $entries,
        problems           => [],
        warnings           => [],
        baseline_failures  => [],
        jobs               => 2,
        parallel_safe      => 1,
        shard              => $shard,
        measurement_digest => 'cd' x 32,
        dependency_digest  => 'ef' x 32,
        inventory          => { mutants => 6, digest => $digest },
        started            => 100,
        finished           => 110,
        %fields,
    );
}

sub work (@counts) {
    my @names = qw(copies walks compiles spawns listings baseline_tests verifications trials trial_kills tests_ahead);
    return { map { $names[$_] => $counts[$_] } 0 .. $#names };
}

sub merged (@parts) {
    my $number = 0;
    return Test::Mutation::Merge::merge( [ map { { name => 'report ' . ++$number, result => $_ } } @parts ] );
}

my @first = ( entry( 1, 'Killed' ),  entry( 3, 'Survived' ), entry( 5, 'Killed' ) );
my @rest  = ( entry( 2, 'Timeout' ), entry( 4, 'Killed' ),   entry( 6, 'NoCoverage' ) );

subtest 'reports from before embedded compiler phases can still show their measured verdicts' => sub {
    my $early = part( '1/2', \@first, compiler_input_protocol => 1 );
    my $old =
      Test::Mutation::Report::Json::parse( Test::Mutation::Report::Json::render( $early, high => 80, low => 60 ) );
    is [ $old->compiler_input_protocol, $old->measurement_digest, $old->entries->[0]{status} ],
      [ 1, 'cd' x 32, 'Killed' ], 'the historical report preserves the protocol, original digest, and verdict';
    is $old->verified_measurement_digest, undef,
      'the earlier digest cannot identify inputs read inside a Perl expression';
    like dies { merged( $old, part( '2/2', \@rest, compiler_input_protocol => 1 ) ) },
      qr/measurement inputs are missing/, 'even matching first-generation shards must be measured again';
    like dies { merged( part( '1/2', \@first ), part( '2/2', \@rest, compiler_input_protocol => 1 ) ) },
      qr/measurement inputs are missing/, 'a current shard cannot certify the earlier measurement';
};

subtest 'reports written without the driver quote parser identity remain readable' => sub {
    my @saved =
      map { Test::Mutation::Report::Json::parse( Test::Mutation::Report::Json::render( $_, high => 80, low => 60 ) ) }
      part( '1/2', \@first, compiler_input_protocol => 2 ), part( '2/2', \@rest, compiler_input_protocol => 2 );
    is [ $saved[0]->compiler_input_protocol, $saved[0]->measurement_digest, $saved[0]->entries->[0]{status} ],
      [ 2, 'cd' x 32, 'Killed' ], 'the earlier JSON preserves its recorded measurement';
    like dies { merged(@saved) }, qr/measurement inputs are missing/,
      'two matching earlier digests cannot verify the driver quote parsers';
};

subtest 'merging applies a common deferred threshold' => sub {
    my $result = merged( part( '1/2', \@first, min_score => 90 ), part( '2/2', \@rest, min_score => 90 ) );
    is [ $result->assessment->@{qw(minimum gate exitCode)} ], [ 90, 'failed', 1 ],
      'the combined score decides the threshold shared by the shard reports';
    my $first = part( '1/2', \@first, min_score => 90 );
    for my $other ( [ undef, 'no minimum score' ], [ 50, 'a minimum score of 50%' ] ) {
        my ( $other_floor, $shown ) = $other->@*;
        my $other_part = part( '2/2', \@rest, min_score => $other_floor );
        is [ Raised::error( sub { merged( $first, $other_part ) } )->@[ 1, 2 ] ],
          [ 'merge-other-floor', "report 2 asks for $shown, and report 1 asks for a minimum score of 90%" ],
          'shards without a common threshold leave the merge without a gate, so it refuses them';
        is [
            Test::Mutation::Merge::merge( [ { name => 'a', result => $first }, { name => 'b', result => $other_part } ],
                70 )->assessment->@{qw(score minimum gate exitCode)}
          ],
          [ 60, 70, 'failed', 1 ],
          'a threshold requested for the whole run settles the disagreement';
    }
    is merged( part( '1/2', \@first ), part( '2/2', \@rest ) )->min_score, undef,
      'shards without any threshold merge without one';
    my @thirds = (
        [ entry( 1, 'Killed' ),   entry( 2, 'Timeout' ) ],
        [ entry( 3, 'Survived' ), entry( 4, 'Killed' ) ],
        [ entry( 5, 'Killed' ),   entry( 6, 'NoCoverage' ) ],
    );
    my @agreeing = map { part( "$_/3", $thirds[ $_ - 1 ], min_score => 90 ) } 1, 2;
    is [ Raised::error( sub { merged( @agreeing, part( '3/3', $thirds[2], min_score => 50 ) ) } )->@[ 1, 2 ] ],
      [ 'merge-other-floor', 'report 3 asks for a minimum score of 50%, and report 1 asks for a minimum score of 90%' ],
      'a disagreeing report after an agreeing one is refused as well';
    my $reports =
      [ { name => 'first', result => $first }, { name => 'second', result => part( '2/2', \@rest, min_score => 90 ) } ];
    my $override = Test::Mutation::Merge::merge( $reports, 50 );
    is [ $override->assessment->@{qw(minimum gate exitCode)} ], [ 50, 'passed', 0 ],
      'a threshold requested for the whole run takes precedence at the exact score that counts the timeout as undetected';
    my $undecided = Test::Mutation::Merge::merge( $reports, 60 );
    is [ $undecided->assessment->@{qw(score minimum gate exitCode)} ], [ 60, 60, 'unavailable', 4 ],
      'the merged timeout leaves a threshold between its two readings undecided';
    my $zero = Test::Mutation::Merge::merge( $reports, 0 );
    is [ $zero->assessment->@{qw(minimum gate exitCode)} ], [ 0, 'passed', 0 ],
      'a zero threshold overrides the higher threshold shared by both shards';
    isa_ok dies { Test::Mutation::Merge::merge( $reports, 'unknown' ) }, ['Error::TypeTiny'],
      'a merge rejects a nonnumeric threshold';
};

subtest 'the parts of one run merge into the result of the whole run' => sub {
    my $whole = merged(
        part(
            '2/2',
            \@rest,
            tests => [
                { name => 't/b.t', duration => 2 },
                { name => 't/a.t', duration => 0.75 },
                { name => 't/c.t', duration => 1 }
            ],
            warnings => [ 'shared warning', 'second warning' ],
            problems => [ { path => 'lib/Odd.pm', problem => 'the file has carriage returns' } ],
            jobs     => 4,
            reused   => 2,
            started  => 90,
            finished => 105,
            stats    => work( 1 .. 10 ),
        ),
        part(
            '1/2', \@first,
            tests    => [ { name => 't/a.t', duration => 0.5 }, { name => 't/c.t', duration => 3 } ],
            warnings => ['shared warning'],
            problems => [ { path => 'lib/Odd.pm', problem => 'the file has carriage returns' } ],
            reused   => 1,
            stats    => work( 10, 20, 30, 40, 50, 60, 70, 80, 90, 100 ),
        ),
    );
    is $whole->stats, work( 11, 22, 33, 44, 55, 66, 77, 88, 99, 110 ), 'the work of every part adds up';
    is [ map { $_->{mutant}->id + 0 } $whole->entries->@* ], [ 1 .. 6 ],
      'the mutants return to the order of the whole run';
    is [ map { $_->{status} } $whole->entries->@* ], [qw(Killed Timeout Survived Killed Killed NoCoverage)],
      'each mutant keeps its status';
    is $whole->tally->{score},                                 60,    'the score covers every part';
    is $whole->shard,                                          undef, 'the result is a whole run';
    is $whole->inventory, { mutants => 6, digest => $digest }, 'the inventory stays';
    is [ sort keys $whole->sources->%* ],                      [ 'lib/A.pm', 'lib/B.pm' ], 'the sources of every part';
    is $whole->tests,
      [ { name => 't/a.t', duration => 0.75 }, { name => 't/b.t', duration => 2 }, { name => 't/c.t', duration => 3 } ],
      'each test appears once with its longest duration';
    is $whole->warnings, [ 'shared warning', 'second warning' ], 'each warning appears once';
    is $whole->problems, [ { path => 'lib/Odd.pm', problem => 'the file has carriage returns' } ],
      'each problem appears once';
    is [ $whole->jobs, $whole->reused, $whole->started, $whole->finished, $whole->parallel_safe ], [ 4, 3, 90, 110, 1 ],
      'the largest job count, the sum of the reused results, and the whole time span';
};

subtest 'parallel safety carries over and every shard must finish' => sub {
    my $one = part( '1/2', \@first, parallel_safe => 0 );
    ok !merged( $one, part( '2/2', \@rest ) )->parallel_safe, 'unsafe parallel tests remain unsafe after merging';
    like Raised::message( sub { merged( $one, part( '2/2', \@rest, interrupted => 'TERM' ) ) } ),
      qr/report 2.*SIGTERM.*rerun/i, 'an interrupted shard must finish even when every identifier is present';
};

subtest 'the ordered test observations decide the final verdicts' => sub {
    my $pass   = { test => 't/a.t', result => 'pass', served => 1, load_failed => 0, bypassed => 0, syntax => undef };
    my $fail   = { $pass->%*, result => 'fail' };
    my $loaded = { $first[0]->%*, observations => [ [$pass] ] };
    my $repeat = { $rest[0]->%*,  observations => [ [$pass], [$fail] ] };
    my $whole  = merged( part( '1/2', [ $loaded, @first[ 1, 2 ] ] ), part( '2/2', [ $repeat, @rest[ 1, 2 ] ] ) );
    is [ $whole->entries->[0]->@{qw(status reason tests_run)} ], [ 'Survived', undef, 1 ],
      'the loaded target and the passing test determine survival';
    is [ $whole->entries->[1]->@{qw(status reason tests_run)} ], [ 'NoVerdict', 'unstable-test', 2 ],
      'a contradictory repeat keeps its own reason';
};

subtest 'replaying a saved inventory preserves the evidence outside its test attempts' => sub {
    isa_ok dies { Test::Mutation::Verdict::conclude_inventory( {} ) }, ['Error::TypeTiny'],
      'the inventory must be an ordered list of entries';
    my $pass = { test => 't/a.t', result => 'pass', served => 1, load_failed => 0, bypassed => 0, syntax => undef };
    for my $case (
        [ 'Pending',    'interrupted',         0, [ [$pass] ], 'Pending',    'interrupted' ],
        [ 'Ignored',    'suppressed',          0, [ [$pass] ], 'Ignored',    'suppressed' ],
        [ 'Ignored',    'same-code-as-mutant', 0, [],          'NoCoverage', 'unreached' ],
        [ 'Ignored',    'same-code-as-mutant', 1, [],          'Ignored',    'same-code-as-mutant' ],
        [ 'NoCoverage', 'not-loaded',          0, [],          'NoCoverage', 'not-loaded' ],
        [ 'Survived',   undef,                 2, [],          'Survived',   undef ],
      )
    {
        my ( $status, $reason, $count, $attempts, $expected, $why ) = @$case;
        my $row      = { %{ entry( 1, $status ) }, reason => $reason, tests_run => $count, observations => $attempts };
        my $replayed = Test::Mutation::Verdict::conclude_inventory( [$row] )->[0];
        is [ $replayed->@{qw(status reason tests_run)} ], [ $expected, $why, $count ],
          "$status with $count recorded tests replays as $expected";
    }
};

subtest 'a compiled duplicate names the first undetected mutant in its own file' => sub {
    my @candidates = map { entry( $_ + 1, (qw(Killed Survived NoCoverage Survived NoCoverage Survived))[$_] ) } 0 .. 5;
    $_->{compiled_digest} = '31' x 32 for @candidates[ 0, 1, 2, 4, 5 ];
    my $whole = merged( part( '1/2', [ @candidates[ 0, 2, 4 ] ] ), part( '2/2', [ @candidates[ 1, 3, 5 ] ] ) );
    is [ map { $_->{status} } $whole->entries->@* ], [qw(Killed Survived Ignored Survived NoCoverage Ignored)],
      'detected mutants, missing digests, and other files are independent';
    for my $pair ( [ 2, 1 ], [ 5, 4 ] ) {
        my ( $duplicate, $first ) = $whole->entries->@[@$pair];
        my $identifier = $first->{mutant}->id;
        is $duplicate->{reason}, 'same-code-as-mutant', 'a duplicate does not count as a missed change';
        like $duplicate->{detail}, qr/\Q$identifier\E/, 'the report identifies the earlier change';
    }
    is $whole->tally->{score}, 25, 'one detection among four distinct valid mutants';
};

subtest 'an empty shard cannot hide conflicting inputs from two measured siblings' => sub {
    my $inventory = inventory(2);
    my $one       = part( '1/3', [ entry( 1, 'Killed' ) ], inventory => $inventory );
    my $two   = sub (%inputs) { return part( '2/3', [ entry( 2, 'Survived' ) ], inventory => $inventory, %inputs ) };
    my $empty = part( '3/3', [], tests => [], inventory => $inventory, dependency_digest => undef );
    for my $order ( [ 2, 0, 1 ], [ 0, 2, 1 ], [ 0, 1, 2 ] ) {
        my $merge = sub (%inputs) { return merged( ( $one, $two->(%inputs), $empty )[@$order] ) };
        is $merge->()->tally->{score}, 50, 'an empty part contributes its inventory position';
        like dies { $merge->( dependency_digest => '03' x 32 ) }, qr/measurement inputs differ/,
          'different dependencies invalidate the combined score';
        like dies { $merge->( measurement_digest => '04' x 32 ) }, qr/measurement inputs differ/,
          'different tests or execution settings invalidate the combined score';
        like dies { $merge->( dependency_digest => undef ) }, qr/inputs are missing.*rerun every shard/,
          'a measured part needs dependency evidence';
    }
};

subtest 'a part of unknown compiler inputs asks for one run in place of a rerun of the shards' => sub {
    my $rerun   = 'report 1: measurement inputs are missing, rerun every shard before merging';
    my $unsplit = 'report 1: measurement inputs are missing because compiler inputs are unknown, '
      . 'measure in one run without --shard';
    for my $case ( [ undef, $rerun ], [ [], $unsplit ], [ ['lib/A.pm'], $unsplit ] ) {
        my ( $unknown, $message ) = @$case;
        my $part = part( '1/2', \@first, measurement_digest => undef, unknown_compiler_inputs => $unknown );
        is [ Raised::error( sub { merged( $part, part( '2/2', \@rest ) ) } )->@[ 1, 2 ] ],
          [ 'input-malformed', $message ], 'the refusal names what a new measurement has to change';
    }
    my $whole = merged( part( '1/2', \@first, unknown_compiler_inputs => ['lib/A.pm'] ), part( '2/2', \@rest ) );
    is [ $whole->tally->{total}, $whole->unknown_compiler_inputs ], [ 6, undef ],
      'a part that names its measurement inputs merges, and the whole run lists no source';
};

subtest 'the whole run keeps the dependency evidence of its measured parts' => sub {
    my $unmeasured = sub ( $shard, $entries ) {
        return part( $shard, $entries, tests => [], dependency_digest => undef );
    };
    is merged( part( '1/2', \@first ), part( '2/2', \@rest ) )->dependency_digest, 'ef' x 32,
      'parts with the same evidence pass it on';
    is merged( $unmeasured->( '1/2', \@first ), part( '2/2', \@rest ) )->dependency_digest, 'ef' x 32,
      'a part that ran no test leaves the evidence to a later part';
    is merged( $unmeasured->( '1/2', \@first ), $unmeasured->( '2/2', \@rest ) )->dependency_digest, undef,
      'parts that ran no test leave the whole run without evidence';
};

subtest 'shards agree on the contents of each shared compiler input' => sub {
    my ( $shared, $extra, $seven, $five ) = map { Digest::SHA::sha256_hex($_) } qw(shared.cfg extra.cfg seven five);
    my $first = part( '1/2', \@first, compiler_inputs => { $shared => $seven } );
    my $both  = { $extra => $five, $shared => $seven };
    my $rest  = part( '2/2', \@rest, compiler_inputs => $both );
    for my $parts ( [ $first, $rest ], [ $rest, $first ] ) {
        is merged(@$parts)->compiler_inputs, $both, 'a file used by one shard joins the matching shared input';
    }
    my $changed = part( '2/2', \@rest, compiler_inputs => { $extra => $five, $shared => $five } );
    for my $parts ( [ $first, $changed ], [ $changed, $first ] ) {
        like dies { merged(@$parts) }, qr/measurement inputs differ.*rerun every shard/,
          'a changed shared file requires a new measurement in either report order';
    }
};

subtest 'merging interleaves uneven shards and omits empty positions' => sub {
    for my $case ( [ 0, [ [], [], [], [] ] ], [ 2, [ [1], [2], [], [] ] ], [ 5, [ [ 1, 5 ], [2], [3], [4] ] ] ) {
        my ( $count, $groups ) = @$case;
        my @reports;
        for my $number ( 1 .. 4 ) {
            my @entries = map { entry( $_, 'Killed' ) } $groups->[ $number - 1 ]->@*;
            push @reports, part( "$number/4", \@entries, inventory => inventory($count) );
        }
        my $result = merged( reverse @reports );
        is [ map { 0 + $_->{mutant}->id } $result->entries->@* ], [ 1 .. $count ],
          "four shards reconstruct all $count mutants in measurement order";
    }
};

subtest 'a cache disagreement in either shard propagates to the whole run' => sub {
    for my $case ( [ 0, 0, 0 ], [ 1, 0, 1 ], [ 0, 1, 1 ], [ 1, 1, 1 ] ) {
        my ( $first_shard, $second_shard, $mismatch ) = @$case;
        my $whole = merged(
            part( '1/2', \@first, cache_mismatch => $first_shard ),
            part( '2/2', \@rest,  cache_mismatch => $second_shard )
        );
        is $whole->cache_mismatch, $mismatch,
          "cache disagreement travels from either shard ($first_shard, $second_shard)";
    }
};

subtest 'a set that is not one complete run is refused' => sub {
    my $one = part( '1/2', \@first );
    my $two = part( '2/2', \@rest );
    isa_ok dies { Test::Mutation::Merge::merge( [ { name => 'report', result => undef } ] ) }, ['Error::TypeTiny'],
      'each named input requires a measured result';
    like Raised::message( sub { merged() } ),     qr/\Amerge needs at least one report/, 'no report';
    like Raised::message( sub { merged($one) } ), qr/\Apart 2 of 2 is missing/,          'a missing part';
    like Raised::message( sub { merged( $one, $one ) } ), qr/\Areport 1 and report 2 both hold part 1 of 2/,
      'a repeated part';
    like Raised::message( sub { merged( $one, part( '2/3', \@rest ) ) } ),
      qr/\Areport 1 holds part 1 of 2, and report 2 holds part 2 of 3/,
      'parts of different splits';
    like Raised::message( sub { merged( part( '1/3', \@first ), part( '3/3', \@rest ) ) } ),
      qr/\Apart 2 of 3 is missing/,
      'a missing middle part';
    like Raised::message( sub { merged( part( '1/4', \@first ), part( '2/4', \@rest ) ) } ),
      qr/\Aparts 3 and 4 of 4 are missing/,
      'two missing parts';
    like Raised::message(
        sub { merged( $one, part( '2/2', \@rest, inventory => { mutants => 6, digest => 'cd' x 32 } ) ) } ),
      qr/\Areport 2 covers other mutants than report 1/, 'a part of another source state';
    like Raised::message( sub { merged( $one, part( '2/2', \@rest, shard => undef ) ) } ),
      qr/\Areport 2 is the report of a whole run, not of a part/, 'a whole run';
    like Raised::message( sub { merged( $one, part( '2/2', \@rest, inventory => undef ) ) } ),
      qr/\Areport 2 names no inventory/,
      'a report without an inventory';
    is Raised::error(
        sub {
            merged( $one,
                part( '2/2', [], baseline_failures => [ { test => 't/a.t', output => q{}, errors => q{} } ] ) );
        }
      ),
      [
        'usage',
        'merge-failed-baseline',
        'report 2 has failing tests in its unmodified run, so its part measured nothing'
      ],
      'a part that never ran';
    like Raised::message( sub { merged( $one, part( '2/2', [ @rest[ 0, 1 ] ] ) ) } ),
      qr/\Areport 2 holds 2 mutants, and part 2 of 2 has 3/, 'a part that lost a mutant';
    like Raised::message( sub { merged( $one, part( '2/2', [ @rest[ 0, 1 ], $first[0] ] ) ) } ),
      qr/\Amutant 000000000001 appears in more than one part/, 'a mutant in two parts';
    for my $changed ( [ @rest[ 1, 0, 2 ] ], [ @rest[ 0, 1 ], entry( 7, 'NoCoverage' ) ], ) {
        like Raised::message( sub { merged( $one, part( '2/2', $changed ) ) } ),
          qr/inventory order/, 'the actual sequence must match the advertised digest';
    }
    like Raised::message(
        sub { merged( $one, part( '2/2', \@rest, inventory => { mutants => 5, digest => $digest } ) ) } ),
      qr/covers other mutants/, 'each advertised size must agree';
    like Raised::message( sub { merged( $one, $two, part( '3/2', [] ) ) } ),
      qr/invalid shard 3\/2/, 'an empty shard outside the declared split is refused';
};

subtest 'an interrupted collection can recover every missing shard' => sub {
    my @reports = map { part( "$_/8", $_ <= 6 ? [ entry( $_, 'Killed' ) ] : [] ) } 1 .. 8;
    my @held    = @reports[ 6, 0, 3 ];
    like Raised::message( sub { merged(@held) } ), qr/\Aparts 2, 3, 5, 6, and 8 of 8 are missing/,
      'the diagnostic identifies all missing parts including the empty eighth shard';
    my $complete = merged( @held, @reports[ 1, 2, 4, 5, 7 ] );
    is [ map { $_->{mutant}->id + 0 } $complete->entries->@* ], [ 1 .. 6 ],
      'supplying exactly the listed parts recovers the measured inventory in order';
};

done_testing;
