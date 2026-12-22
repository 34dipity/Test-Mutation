use v5.36;
use Test2::V0;
use lib 't/contract/lib', 't/e2e/lib', 't/lib';
use Fixture qw(write_file);
use PhysicalPath;
use Samples;
use World;
use Test::Mutation::Report::Comparison;
use Test::Mutation::Report::Json;
use Test::Mutation::Report::Markdown;
use Test::Mutation::Report::Sarif;
use Test::Mutation::Settings;
use Test::Mutation::Tree;

my $project = PhysicalPath::temporary();

sub saved ( $path, @facts ) {
    my $text = Test::Mutation::Report::Json::render( Samples::result(@facts), high => 80, low => 60 );
    write_file( "$project/$path", $text );
    return Test::Mutation::Report::Json::parse($text);
}

sub printed (@words) {
    my $observation = World::observe( [ 'report', @words ], cwd => $project );
    return [ $observation->@{qw(exit stdout stderr)} ];
}

subtest 'two settings give the form of a saved report and the report before it' => sub {
    my @rows = grep { $_->name =~ /\A(?:as|compare)\z/ } Test::Mutation::Settings::rows()->@*;
    is [ map { $_->name } @rows ], [qw(as compare)], 'the table holds both settings' or return;
    is [ map { [ $_->placeholder, $_->expects, $_->default_text, $_->group ] } @rows ],
      [ [ 'NAME', 'markdown or sarif', 'markdown', 'report' ], [ 'FILE', 'a file', 'none', 'report' ] ],
      'their rows in the table';
    my @configs = map { Test::Mutation::Settings::of_call( { root => $project, $_->%* } ) } {},
      { as => 'sarif', compare => 'before.json' };
    is [ map { [ $_->as, $_->compare ] } @configs ], [ [ 'markdown', undef ], [ 'sarif', 'before.json' ] ],
      'the configuration holds their values';
};

subtest 'the command prints the report of the project or a named one in either form' => sub {
    my $own   = saved( 'mutation-report/mutation.json', statuses => [qw(Killed Survived)] );
    my $named = saved( 'parts/named.json',              statuses => ['NoCoverage'] );
    write_file( "$project/form.toml", qq{as = "sarif"\nreport-dir = "parts"\n} );
    is printed(), [ 0, Test::Mutation::Report::Markdown::render($own), q{} ], 'the report of the project as Markdown';
    is printed( '--as', 'sarif' ),  [ 0, Test::Mutation::Report::Sarif::render($own), q{} ], 'the same report as SARIF';
    is printed('parts/named.json'), [ 0, Test::Mutation::Report::Markdown::render($named), q{} ], 'a named report';
    is printed( '--config', 'form.toml' ),
      [ 2, q{}, "mutation: cannot read parts/mutation.json: No such file or directory\n" ],
      'the report of the configured directory is absent';
    is printed( '--config', 'form.toml', 'parts/named.json' ),
      [ 0, Test::Mutation::Report::Sarif::render($named), q{} ], 'the configured form of a named report';
};

subtest 'the paths of a SARIF log start from the checkout of GitHub Actions' => sub {
    my $own   = saved( 'mutation-report/mutation.json', statuses => ['Survived'] );
    my $place = Test::Mutation::Tree::name($project) . q{/};
    my %fact  = ( cwd => $project, env => { GITHUB_WORKSPACE => Test::Mutation::Tree::parent($project) } );
    is World::observe( [ 'report', '--as', 'sarif' ], %fact )->{stdout},
      Test::Mutation::Report::Sarif::render( $own, undef, $place ), 'the directory of the project precedes them';
    is World::observe( ['report'], %fact )->{stdout}, Test::Mutation::Report::Markdown::render($own),
      'a path in Markdown starts from the project';
};

subtest 'the command compares a saved report with an earlier one of the whole project' => sub {
    my $before  = saved( 'parts/before.json', statuses => ['Killed'] );
    my $after   = saved( 'parts/after.json',  statuses => ['Survived'] );
    my $changes = Test::Mutation::Report::Comparison::changes( before => $before, after => $after );
    is [ map { $_->{change} } $changes->@* ], ['new'], 'the later report has a new undetected change';
    is printed( 'parts/after.json', '--compare', 'parts/before.json' ),
      [ 0, Test::Mutation::Report::Markdown::render( $after, $changes ), q{} ], 'the comparison as Markdown';
    is printed( 'parts/after.json', '--compare', 'parts/before.json', '--as', 'sarif' ),
      [ 0, Test::Mutation::Report::Sarif::render( $after, $changes ), q{} ], 'and as SARIF';
    saved( 'parts/part.json', statuses => ['Killed'], selection => { since => 'main' } );
    is printed( 'parts/after.json', '--compare', 'parts/part.json' ),
      [ 2, q{}, "mutation: cannot compare with parts/part.json, because its run did not cover the whole project\n" ],
      'an earlier report of a part would turn every other change into a new one';
};

done_testing;
