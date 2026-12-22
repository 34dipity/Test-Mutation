use v5.36;
use Test2::V0;
use lib 't/contract/lib', 't/e2e/lib', 't/lib';
use Fixture qw(write_file);
use PhysicalPath;
use Samples;
use World;
use Test::Mutation::Report::Json;
use Test::Mutation::Report::Markdown;
use Test::Mutation::Report::Sarif;
use Test::Mutation::Settings;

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

done_testing;
