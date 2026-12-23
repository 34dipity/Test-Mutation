use v5.36;
use Test2::V0;
use lib 't/contract/lib';
use Samples;
use Test::Mutation::NativePath;
use Test::Mutation::Report::GitHub;
use Test::Mutation::Report::Html;
use Test::Mutation::Report::Json;
use Test::Mutation::Report::Markdown;
use Test::Mutation::Report::Results;
use Test::Mutation::Report::Terminal;

my $ascii   = 'cafe';
my $native  = "caf\xc3\xa9";
my $letters = Test::Mutation::NativePath::text($native);

sub measured ($stem) {
    my %observed = ( test => "t/$stem.t", served => 1, load_failed => 0, bypassed => 0, syntax => undef );
    my $result   = Samples::result(
        path                    => "lib/$stem.pm",
        test                    => "t/$stem.t",
        statuses                => [qw(Killed Survived NoCoverage Timeout)],
        root                    => "/project/$stem",
        problems                => [ { path => "lib/$stem-skipped.pm", problem => "no end of \x{65e5}" } ],
        selection               => { since => "$stem-branch", paths => { "lib/$stem.pm" => [ [ 1, 4 ] ] } },
        unknown_compiler_inputs => ["lib/$stem.pm"],
    );
    $_->{observations} = [ [ { %observed, result => 'fail' } ] ] for $result->entries->@*;
    return $result;
}

sub failed ($stem) {
    my $failure = { test => "t/$stem.t", output => "not ok 1\n", errors => "# \x{65e5}\n" };
    return Samples::result( baseline_failures => [$failure] );
}

sub shows_the_letters ( $name, $make, $render ) {
    my ( $plain, $shown ) = map { $render->( $make->($_) ) } $ascii, $native;
    like $plain, qr/$ascii/, "$name names a file or a test";
    is $shown, $plain =~ s/$ascii/$letters/gr, "$name shows the letters of a native name and nothing else differs";
    return;
}

subtest 'the rows that several reports share' => sub {
    my $rows = sub ($result) {
        my @entries = $result->entries->@*;
        return join "\n", Test::Mutation::Report::Results::overview($result)->@*,
          ( map { $_->{cells}->@* } Test::Mutation::Report::Results::files($result)->@* ),
          ( map { Test::Mutation::Report::Results::heading( $_->{mutant} ) } @entries ),
          ( map { Test::Mutation::Report::Results::explanation($_)->@* } @entries ),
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

done_testing;
