use v5.36;
use Test2::V0;
use lib 't/lib';
use PhysicalPath;
use Test::Mutation::Settings;

my $project = PhysicalPath::temporary();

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

done_testing;
