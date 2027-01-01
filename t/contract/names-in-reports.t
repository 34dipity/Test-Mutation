use v5.36;
use Encode ();
use Test2::V0;
use lib 't/contract/lib', 't/lib';
use PhysicalPath;
use Samples;
use World;
use Test::Mutation::NativePath;
use Test::Mutation::Report::Events;
use Test::Mutation::Report::GitHub;
use Test::Mutation::Report::Html;
use Test::Mutation::Report::Json;
use Test::Mutation::Report::Markdown;
use Test::Mutation::Report::Patch;
use Test::Mutation::Report::Results;
use Test::Mutation::Report::Sarif;
use Test::Mutation::Report::Terminal;
use Test::Mutation::Runner;
use Test::Mutation::Source;

my $ascii   = 'cafe';
my $native  = "caf\xc3\xa9";
my $letters = Test::Mutation::NativePath::text($native);

sub measured ($stem) {
    my %seen = ( test => "t/$stem.t", result => 'fail', served => 1, load_failed => 0, bypassed => 0, syntax => undef );
    my $result = Samples::result(
        path                    => "lib/$stem.pm",
        test                    => "t/$stem.t",
        statuses                => [qw(Killed Survived NoCoverage Timeout)],
        root                    => "/project/$stem",
        problems                => [ { path => "lib/$stem-skipped.pm", problem => "no end of \x{65e5}" } ],
        selection               => { since => "$stem-branch", paths => { "lib/$stem.pm" => [ [ 1, 4 ] ] } },
        unknown_compiler_inputs => ["lib/$stem.pm"],
    );
    $_->{observations} = [ [ {%seen} ] ] for $result->entries->@*;
    $_->{by}           = $seen{test}     for grep { $_->{status} eq 'Timeout' } $result->entries->@*;
    return $result;
}

sub failed ($stem) {
    my $failure = { test => "t/$stem.t", output => "not ok 1\n", errors => "# \x{65e5}\n" };
    return Samples::result( baseline_failures => [$failure] );
}

sub unparsed ($stem) {
    my $result = Samples::result( path => "lib/$stem.pm", statuses => ['CompileError'], root => "/project/$stem" );
    $_->{reason} = 'parse' for $result->entries->@*;
    return $result;
}

sub shows_the_letters ( $name, $make, $render ) {
    my ( $plain, $shown ) = map { $render->( $make->($_) ) } $ascii, $native;
    like $plain, qr/$ascii/, "$name names a file or a test";
    is $shown, $plain =~ s/$ascii/$letters/gr, "$name shows the letters of a native name and nothing else differs";
    return;
}

subtest 'the rows that several reports share' => sub {
    my $of_entry = sub ($entry) {
        return Test::Mutation::Report::Results::heading( $entry->{mutant} ),
          Test::Mutation::Report::Results::explanation($entry)->@*;
    };
    my $rows = sub ($result) {
        return join "\n", Test::Mutation::Report::Results::overview($result)->@*,
          ( map { $_->{cells}->@* } Test::Mutation::Report::Results::files($result)->@* ),
          ( map { $of_entry->($_) } $result->entries->@* ),
          Test::Mutation::Report::Results::caveats($result)->@*;
    };
    shows_the_letters( 'a measurement',         \&measured, $rows );
    shows_the_letters( 'a failed original run', \&failed,   $rows );
};

subtest 'the reports for a reader' => sub {
    my %render = (
        terminal => sub ($result) { return Test::Mutation::Report::Terminal::render( $result, color => 0 ) },
        Markdown => sub ($result) { return Test::Mutation::Report::Markdown::render($result) },
        GitHub   => sub ($result) {
            my $below = $result->root =~ s{\A/project/}{}r . q{/};
            return Test::Mutation::Report::GitHub::summary($result)
              . Test::Mutation::Report::GitHub::annotations( $result, $below );
        },
    );
    shows_the_letters( "the $_ report of a measurement",         \&measured, $render{$_} ) for sort keys %render;
    shows_the_letters( "the $_ report of a failed original run", \&failed,   $render{$_} ) for qw(terminal Markdown);
};

subtest 'a name in characters beside the names of the file system' => sub {
    my $foreign = "\x{65e5}.t";
    my $mixed   = sub ($stem) {
        my $result = measured($stem);
        for my $entry ( $result->entries->@* ) {
            push $entry->{covered_by}->@*, $foreign;
            push $entry->{observations}[0]->@*, { $entry->{observations}[0][0]->%*, test => $foreign };
        }
        $result->selection->{paths}{$foreign} = [];
        return $result;
    };
    my $listed = sub ($result) {
        return join "\n", Test::Mutation::Report::Terminal::render( $result, color => 0 ),
          map { Test::Mutation::Report::Results::explanation($_)->@* } $result->entries->@*;
    };
    shows_the_letters( 'a list of names', $mixed, $listed );

    my $below = sub ($stem) { return Samples::result( path => $foreign, statuses => ['Survived'], root => $stem ) };
    my $place = sub ($result) { return Test::Mutation::Report::GitHub::annotations( $result, $result->root . q{/} ) };
    shows_the_letters( 'a file below a directory', $below, $place );
};

subtest 'the report files' => sub {
    my @thresholds = ( high => 80, low => 60 );
    my %render     = (
        JSON => sub ($result) { return Test::Mutation::Report::Json::render( $result, @thresholds ) },
        HTML => sub ($result) {
            return join "\n", grep { /caf/ } split /\n/, Test::Mutation::Report::Html::render( $result, @thresholds );
        },
    );
    for my $form ( sort keys %render ) {
        shows_the_letters( "the $form report of a measurement",         \&measured, $render{$form} );
        shows_the_letters( "the $form report of a failed original run", \&failed,   $render{$form} );
    }
};

subtest 'the log of a static analysis' => sub {
    my $log = sub ($result) {
        my $below = $result->root =~ s{\A/project/}{}r . q{/};
        my $text  = Test::Mutation::Report::Sarif::render( $result, undef, $below );
        $text =~ s/((?:%[0-9A-F]{2})+)/Encode::decode( 'UTF-8', pack 'H*', $1 =~ tr{%}{}dr )/ge;
        return $text =~ s/"[0-9a-f]{64}"/"digest of a place"/gr;
    };
    shows_the_letters( 'a measurement',     \&measured, $log );
    shows_the_letters( 'an invalid change', \&unparsed, $log );
};

subtest 'the event file' => sub {
    my $events = sub ($result) {
        my $path    = PhysicalPath::temporary() . '/events.jsonl';
        my $listen  = Test::Mutation::Report::Events::listener( $path, 'events.jsonl' );
        my ($entry) = $result->entries->@*;
        $listen->( 'phase',             { name     => 'baseline' } );
        $listen->( 'baseline_test',     { test     => $entry->{by}, passed => 1 } );
        $listen->( 'baseline_finished', { failures => [ { test => $entry->{by} } ] } );
        $listen->( 'mutant_finished',   $entry );
        $listen->( 'report_written',    { path => $result->root } );
        return Encode::decode( 'UTF-8', Test::Mutation::Source::read_bytes($path) ) =~ s/"time":[0-9.]+/"time":0/gr;
    };
    shows_the_letters( 'a measurement', \&measured, $events );
};

sub printed ( $result, @words ) {
    my $directory = PhysicalPath::temporary();
    my $summary   = "$directory/summary.md";
    no warnings 'redefine';
    local *Test::Mutation::Runner::run = sub { return $result };
    my $run     = World::observe( \@words, cwd => $directory, env => { GITHUB_STEP_SUMMARY => $summary } );
    my $written = -e $summary ? Test::Mutation::Source::read_bytes($summary) : q{};
    return Encode::decode( 'UTF-8', $run->{stdout} . $run->{stderr} . $written );
}

subtest 'the lines of a command' => sub {
    my $run = sub ($result) {
        my $reports = 'reports-' . $result->root =~ s{\A/project/}{}r;
        return printed( $result, 'run', '--github', '--format', 'json', '--report-dir', $reports );
    };
    my $baseline = sub ($result) { return printed( $result, 'baseline' ) };
    my $patch    = sub ($result) {
        my $mutant = $result->entries->[0]{mutant};
        return Test::Mutation::Report::Patch::render( text => $result->sources->{ $mutant->path }, mutant => $mutant );
    };
    shows_the_letters( 'a measurement',         \&measured, $run );
    shows_the_letters( 'an invalid change',     \&unparsed, $run );
    shows_the_letters( 'a failed original run', \&failed,   $baseline );
    shows_the_letters( 'a patch',               \&measured, $patch );
};

sub names ($result) {
    my ( $selection, @entries ) = ( $result->selection, $result->entries->@* );
    my @names = (
        $result->root,
        ( keys $result->sources->%* ),
        ( map { $_->{name} } $result->tests->@* ),
        ( map { $_->{path} } $result->problems->@* ),
        ( map { $_->{test} } $result->baseline_failures->@* ),
        ( $selection->{since} // (), keys %{ $selection->{paths} || {} } ),
        @{ $result->unknown_compiler_inputs || [] },
        ( map { ( $_->{mutant}->path, $_->{by} // (), $_->{covered_by}->@* ) } @entries ),
        ( map { $_->{test} } map { @$_ } map { @{ $_->{observations} || [] } } @entries ),
    );
    return [ map { [ $_, utf8::is_utf8($_) ? 'characters' : 'bytes' ] } @names ];
}

subtest 'a saved report leads back to the names of the file system' => sub {
    is [ map { $_->{status} } grep { defined $_->{by} } measured($native)->entries->@* ], [qw(Killed Timeout)],
      'a detected change and a timeout name the deciding test';
    for my $result ( map { ( measured($_), failed($_) ) } $ascii, $native ) {
        my $saved = Test::Mutation::Report::Json::render( $result, high => 80, low => 60 );
        is names( Test::Mutation::Report::Json::parse($saved) ), names($result), 'every name keeps its bytes';
    }
};

done_testing;
