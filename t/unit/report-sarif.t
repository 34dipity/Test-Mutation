use v5.36;
use Test2::V0;
use JSON::PP ();
use lib 't/contract/lib';
use Samples;
use Test::Mutation::Mutant::Fingerprint;

subtest 'the log holds one result for each undetected change and each timeout' => sub {
    my $loaded = eval { require Test::Mutation::Report::Sarif };
    ok $loaded, 'the module loads' or return;
    my $result   = Samples::result( statuses => [qw(Killed Survived NoCoverage Timeout Ignored)] );
    my $text     = $result->sources->{'lib/Sample.pm'};
    my $reported = sub ( $number, $level, $heading ) {
        my $mutant = $result->entries->[ $number - 1 ]{mutant};
        my $place  = {
            artifactLocation => { uri => 'lib/Sample.pm', uriBaseId => 'PROJECTROOT' },
            region           => { startLine => $number, startColumn => 23, endLine => $number, endColumn => 24 },
        };
        return {
            ruleId              => 'arithmetic',
            ruleIndex           => 0,
            level               => $level,
            message             => { text => "$heading: replaced + with - (" . $mutant->id . ').' },
            locations           => [ { physicalLocation => $place } ],
            partialFingerprints =>
              { 'testMutationSite/v1' => Test::Mutation::Mutant::Fingerprint::of_site( $mutant, $text ) },
        };
    };
    my $log = JSON::PP->new->decode( Test::Mutation::Report::Sarif::render($result) );
    is $log->{version}, '2.1.0', 'the log names its version';
    my ($run) = $log->{runs}->@*;
    is $run->{results},
      [
        $reported->( 2, 'warning', 'Survived' ),
        $reported->( 3, 'warning', 'No coverage' ),
        $reported->( 4, 'note',    'Timeout' ),
      ],
      'each result has a rule, a place, and a fingerprint that the lines before it leave unchanged';
    is $run->{columnKind}, 'unicodeCodePoints', 'a column counts characters';
};

subtest 'the log describes the rule of each result and the root of the paths' => sub {
    my $result = Samples::result( statuses => [qw(Survived Survived Survived)] );
    for my $entry ( $result->entries->@[ 0, 2 ] ) {
        $entry->{mutant} = Test::Mutation::Mutant->new( $entry->{mutant}->%*, mutator => 'later-mutator' );
    }
    my $log = JSON::PP->new->decode( Test::Mutation::Report::Sarif::render($result) );
    is $log->{'$schema'}, 'https://docs.oasis-open.org/sarif/sarif/v2.1.0/errata01/os/schemas/sarif-schema-2.1.0.json',
      'the log names its schema';
    my ($run) = $log->{runs}->@*;
    is $run->{originalUriBaseIds},
      { PROJECTROOT => { description => { text => 'The root directory of the project.' } } },
      'the base of the paths has a description and no place on the disk';
    my $help = join q{ }, 'Run mutation show with the identifier in the message to see the change.',
      'Add a test that fails with the change.',
      'If the change keeps the behavior, suppress it with a ## no mutate comment and its reason.';
    my $rule = sub ( $id, $text ) {
        my $full = "$text A result is a change that no test detected.";
        my %text = ( shortDescription => $text, fullDescription => $full, help => $help );
        return { id => $id, map { $_ => { text => $text{$_} } } keys %text };
    };
    is $run->{tool}{driver}{rules},
      [
        $rule->( 'arithmetic',    'Replaces an arithmetic operator with its counterpart.' ),
        $rule->( 'later-mutator', 'Applies a mutator that this version does not describe.' ),
      ],
      'the rules have the names and the descriptions of the mutators in the results';
    is [ map { $_->{ruleIndex} } $run->{results}->@* ], [ 1, 0, 1 ], 'each result points at its rule';
};

subtest 'a path is a URI reference, and a brace in a message starts no placeholder' => sub {
    my %reference = (
        'lib/a b/%7E[1]:~-._.pm' => 'lib/a%20b/%257E%5B1%5D%3A~-._.pm',
        "lib/\xc3\xa9.pm"        => 'lib/%C3%A9.pm',
        "lib/\x{65e5}.pm"        => 'lib/%E6%97%A5.pm',
    );
    local $^O = 'linux';
    for my $path ( sort keys %reference ) {
        my $result = Samples::result( statuses => ['Survived'] );
        my ($entry) = $result->entries->@*;
        $result->sources->{$path} = $result->sources->{'lib/Sample.pm'};
        my %fields = ( path => $path, description => 'x{1} to y{}' );
        $entry->{mutant} = Test::Mutation::Mutant->new( $entry->{mutant}->%*, %fields );
        my $log = JSON::PP->new->decode( Test::Mutation::Report::Sarif::render($result) );
        my ($reported) = $log->{runs}[0]{results}->@*;
        is $reported->{locations}[0]{physicalLocation}{artifactLocation}{uri}, $reference{$path},
          "the reference $reference{$path} keeps the bytes of a native path";
        is $reported->{message}{text}, 'Survived: x{{1}} to y{{}} (000000000001).', 'each brace is doubled';
    }
};

subtest 'a reference spells the name of a Windows file in UTF-8' => sub {
    my $reference = sub ( $page, $name ) {
        my $result = Samples::result( statuses => ['Survived'], path => "lib/$name.pm" );
        local $^O = 'MSWin32';
        local $INC{'Win32.pm'} = __FILE__;
        no warnings qw(once redefine);
        local *Win32::GetACP = sub { return $page };
        my $log = JSON::PP->new->decode( Test::Mutation::Report::Sarif::render( $result, undef, "apps/$name/" ) );
        return $log->{runs}[0]{results}[0]{locations}[0]{physicalLocation}{artifactLocation}{uri};
    };
    is $reference->( 932, "\x93\xfa" ), 'apps/%E6%97%A5/lib/%E6%97%A5.pm',
      'the code page gives the characters of a native name';
    utf8::upgrade( my $foreign = "caf\x{e9}" );
    is $reference->( 1251, $foreign ), 'apps/caf%C3%A9/lib/caf%C3%A9.pm',
      'and a name from another system keeps its characters';
};

subtest 'the directory of the project in its checkout precedes each path' => sub {
    my $result = Samples::result( statuses => ['Survived'] );
    my $text   = eval { Test::Mutation::Report::Sarif::render( $result, undef, 'apps/a b/' ) };
    ok defined $text, 'the log takes the directory' or return;
    my ($run) = JSON::PP->new->decode($text)->{runs}->@*;
    is $run->{results}[0]{locations}[0]{physicalLocation}{artifactLocation},
      { uri => 'apps/a%20b/lib/Sample.pm', uriBaseId => 'CHECKOUTROOT' }, 'the path starts from the checkout';
    is $run->{originalUriBaseIds},
      { CHECKOUTROOT => { description => { text => 'The root directory of the checkout.' } } },
      'and the base of the paths says so';
};

subtest 'a comparison gives each result its state against the earlier report' => sub {
    my $result = Samples::result( statuses => [qw(Killed Survived NoCoverage Timeout Ignored NoVerdict CompileError)] );
    my %entry  = map { $_->{status} => $_ } $result->entries->@*;
    my %state  = (
        'detected NoCoverage Killed'      => 'absent at line 3',
        'new - Survived'                  => 'new at line 2',
        'new Killed NoCoverage'           => 'new at line 3',
        'new Timeout Survived'            => 'updated at line 2',
        'remaining NoCoverage Survived'   => 'updated at line 2',
        'remaining Survived Survived'     => 'unchanged at line 2',
        'removed Survived -'              => 'absent at line 2',
        'suppressed Timeout Ignored'      => 'absent at line 4',
        'undecided - Timeout'             => 'new at line 4',
        'undecided Killed CompileError'   => undef,
        'undecided Survived CompileError' => 'absent at line 2',
        'undecided Survived NoVerdict'    => undef,
        'undecided Survived Timeout'      => 'updated at line 4',
        'unmeasured Survived -'           => undef,
    );
    my @changes;
    for my $pair ( sort keys %state ) {
        my ( $change, @sides ) = split / /, $pair;
        my ( $before, $after ) = @entry{@sides};
        push @changes, { change => $change, site => $pair, before => $before, after => $after };
    }
    my $text = eval { Test::Mutation::Report::Sarif::render( $result, \@changes ) };
    ok defined $text, 'the log takes the changes of a comparison' or return;
    my %told;
    for my $reported ( JSON::PP->new->decode($text)->{runs}[0]{results}->@* ) {
        my $line = $reported->{locations}[0]{physicalLocation}{region}{startLine};
        $told{ $reported->{partialFingerprints}{'testMutationSite/v1'} } = "$reported->{baselineState} at line $line";
    }
    delete @state{ grep { !defined $state{$_} } keys %state };
    is \%told, \%state, 'an absent result describes the earlier report, and an undecided change has no result';
};

subtest 'the log tells whether the run finished and what limits its results' => sub {
    my $invocations = sub ( $result, @changes ) {
        my $text = Test::Mutation::Report::Sarif::render( $result, @changes );
        return JSON::PP->new->decode($text)->{runs}[0]{invocations};
    };
    is $invocations->( Samples::result( statuses => ['Survived'] ) ),
      [ { executionSuccessful => T(), toolExecutionNotifications => [] } ], 'a complete run needs no notification';
    my $result = Samples::result(
        statuses    => [qw(Survived NoVerdict Pending)],
        warnings    => ['the tests write {} to one file'],
        problems    => [ { path => 'lib/B.pm', problem => 'no *.pm file' } ],
        interrupted => 'INT',
    );
    my ($entry) = $result->entries->@*;
    my $told = sub ( $level, $text ) { return { level => $level, message => { text => $text } } };
    is $invocations->( $result, [ { change => 'unmeasured', site => 'a site', before => $entry, after => undef } ] ),
      [
        {
            executionSuccessful        => F(),
            toolExecutionNotifications => [
                $told->( 'error',   'interrupted by SIGINT' ),
                $told->( 'warning', 'warning: the tests write {{}} to one file' ),
                $told->( 'warning', 'skipped lib/B.pm: no *.pm file' ),
                $told->( 'warning', 'earlier changes not measured now: 1' ),
                $told->( 'warning', 'changes without a verdict: 2' ),
            ],
        }
      ],
      'an error tells why the run failed, and each warning names a limit';
};

done_testing;
