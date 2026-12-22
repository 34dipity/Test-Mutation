use v5.36;
use Test2::V0;
use lib 't/e2e/lib', 't/lib';
use PhysicalPath;
use Fixture qw(write_file);
use Test::Mutation::Select;
use Test::Mutation::Settings;

my $project = PhysicalPath::temporary();
my $add     = 'sub add { return $_[0] + $_[1] }';
write_file( "$project/lib/A.pm",     "package A;\n$add\n1;\n" );
write_file( "$project/lib/Old/B.pm", "package Old::B;\n$add\n1;\n" );
write_file( "$project/lib/Old/C.pm", "package Old::C;\n$add    ## no mutate (arithmetic): the comment\n1;\n" );

sub selected ( $entries, %choice ) {
    my $settings = delete $choice{settings} || {};
    my $config   = Test::Mutation::Settings::of_call( { root => $project, suppress => $entries, %$settings } );
    return Test::Mutation::Select::resolve( config => $config, %choice );
}

sub reasons ( $entries, %choice ) {
    my @suppressed = grep { $_->suppressed } selected( $entries, %choice )->mutants->@*;
    return [ map { join q{ }, $_->path, $_->mutator, $_->suppression_reason } @suppressed ];
}

subtest 'an entry covers its mutators in the files that its glob names' => sub {
    my $comment = 'lib/Old/C.pm arithmetic the comment';
    my $old     = 'lib/Old/*.pm (arithmetic): the old code';
    is reasons( [], settings => { cache => 0 } ), [$comment], 'a comment alone';
    is reasons( [$old], settings => { cache => 0 } ), [ 'lib/Old/B.pm arithmetic the old code', $comment ],
      'an entry covers a file without a comment, and the comment of a file wins';
    my $analyze = Test::Mutation::Syntax::PPI->can('analyze');
    my @analyzed;
    no warnings 'redefine';
    local *Test::Mutation::Syntax::PPI::analyze = sub ($source) {
        push @analyzed, $source->path;
        return $analyze->($source);
    };
    is reasons( [] ),        [$comment],                               'the comment before any entry';
    is [ splice @analyzed ], [qw(lib/A.pm lib/Old/B.pm lib/Old/C.pm)], 'the first run analyzes every file';
    is reasons( [ 'lib/**/*.pm (arithmetic): every file', $old ] ),
      [ 'lib/A.pm arithmetic every file', 'lib/Old/B.pm arithmetic the old code', $comment ], 'the last entry wins';
    is [ splice @analyzed ], [qw(lib/A.pm lib/Old/B.pm lib/Old/C.pm)], 'entries change the analysis of their files';
    is reasons( [$old] ),    [ 'lib/Old/B.pm arithmetic the old code', $comment ], 'one entry';
    is [ splice @analyzed ], [qw(lib/Old/B.pm lib/Old/C.pm)], 'and leave the analysis of another file stored';
    is reasons( [] ),        [$comment],                      'a removed entry suppresses nothing';
    is \@analyzed,           [],                              'and the first analysis is still stored';
};

done_testing;
