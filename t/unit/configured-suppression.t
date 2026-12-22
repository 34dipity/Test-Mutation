use v5.36;
use Test2::V0;
use lib 't/e2e/lib', 't/lib';
use PhysicalPath;
use Fixture qw(write_file);
use Raised;
use Test::Mutation::Select;
use Test::Mutation::Settings;

my $project = PhysicalPath::temporary();
my $add     = 'sub add { return $_[0] + $_[1] }';
write_file( "$project/lib/A.pm",     "package A;\n$add\n1;\n" );
write_file( "$project/lib/Old/B.pm", "package Old::B;\n$add\n1;\n" );
write_file( "$project/lib/Old/C.pm", "package Old::C;\n$add    ## no mutate (arithmetic): the comment\n1;\n" );

sub selected ( $entries, %choice ) {
    my $settings = delete $choice{settings} || {};
    my %given    = ( root => $project, %$settings );
    $given{suppress} = $entries if $entries;
    my $config = Test::Mutation::Settings::of_call( \%given );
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

subtest 'a mutant tells whether the settings or a comment suppressed it' => sub {
    my $configured = Test::Mutation::Mutant->can('suppressed_by_setting');
    ok $configured, 'the origin of a suppression' or return;
    my $origins = sub ( $entries, %settings ) {
        my @mutants = grep { $_->mutator eq 'arithmetic' } selected( $entries, settings => \%settings )->mutants->@*;
        return { map { $_->path => [ $_->suppressed, $_->$configured ] } @mutants };
    };
    my %expected = ( 'lib/A.pm' => [ 0, 0 ], 'lib/Old/B.pm' => [ 1, 1 ], 'lib/Old/C.pm' => [ 1, 0 ] );
    my $entry    = 'lib/Old/*.pm (arithmetic): the old code';
    is $origins->( [$entry], cache => $_ ), \%expected, "with the cache $_" for 0, 1, 1;
};

subtest 'an entry with an unknown mutator or without a selected file ends the selection' => sub {
    my $refusal = sub ( $entries, %settings ) {
        return Raised::message( sub { selected( $entries, settings => \%settings ) } );
    };
    is $refusal->( [ 'lib/A.pm (nope, arithmetic): one', 'lib/A.pm (none): two' ] ), 'unknown mutator: nope, none',
      'the unknown names of all entries';
    my $old = 'lib/Old/*.pm (arithmetic): old';
    is $refusal->( [ $old, 'lib/Gone.pm (arithmetic): gone' ] ),
      'suppress pattern "lib/Gone.pm" matches no project file', 'a file that is gone';
    is $refusal->( [$old], source => ['lib/A.pm'] ), 'suppress pattern "lib/Old/*.pm" matches no project file',
      'files outside the source files of the same place';
    write_file( "$project/other.toml", qq{source = ["lib/A.pm"]\nsuppress = ["$old"]\n} );
    is $refusal->( undef, config => 'other.toml' ),
      'other.toml: suppress pattern "lib/Old/*.pm" matches no project file', 'an entry of the configuration file';
    write_file( "$project/other.toml", qq{suppress = ["$old"]\n} );

    for my $later ( [ source => ['lib/A.pm'] ], [ source_exclude => ['lib/Old/*'] ] ) {
        is $refusal->( undef, config => 'other.toml', @$later ), undef, "a later layer with other files by $later->[0]";
    }
};

subtest 'an entry that covers no mutant ends the selection together with the broken comments' => sub {
    my $told = sub ( $entries, %choice ) {
        return Raised::message( sub { selected( $entries, %choice ) } );
    };
    my @used = ( 'lib/A.pm (arithmetic)', 'lib/A.pm (number-literal)', 'lib/Old/C.pm (arithmetic)' );
    is $told->( [ map { "$_: used" } @used, 'lib/**/*.pm (arithmetic, regex-anchor)' ] ), undef,
      "each entry covers a mutant, in $_"
      for 'a new analysis', 'the stored analysis';
    my $idle   = 'lib/Old/*.pm (regex-anchor): idle';
    my $unused = qq{suppress "$idle" suppresses no mutant};
    is $told->( [$idle], operands => ['lib/Old/B.pm'] ),                   undef, 'a run without one file of the entry';
    is $told->( [$idle], changed  => { 'lib/Old/C.pm' => [ [ 2, 2 ] ] } ), undef, 'a run of the changed lines';
    is $told->( [$idle], baseline_only => 1 ),                             undef, 'a run of the unmodified tests';
    is $told->( [$idle], operands => ['lib/Old'] ), "invalid suppressions: $unused", 'a run of all files of the entry';
    write_file( "$project/other.toml", qq{suppress = ["$idle"]\n} );
    my %other = ( config => 'other.toml' );
    is $told->( undef, settings => \%other ), "invalid suppressions: other.toml: $unused", 'the configuration file';
    is $told->( undef, settings => { %other, source => ['lib/Old/B.pm'] } ), undef, 'files that a later layer chooses';
    is $told->( undef, settings => { %other, source => ['lib/Old/?.pm'] } ),
      "invalid suppressions: other.toml: $unused",
      'a later layer that chooses every file of the entry';
    write_file( "$project/gone.toml", qq{suppress = ["lib/Gone.pm (arithmetic): gone"]\n} );
    is $told->( undef, settings => { config => 'gone.toml', source => ['lib/A.pm'] } ),
      'gone.toml: suppress pattern "lib/Gone.pm" matches no project file', 'a file that is gone for every layer';
    write_file( "$project/lib/Old/D.pm", "package Old::D;\r1;\n" );
    is $told->( [$idle] ), undef, 'a file without an analysis';
    write_file( "$project/lib/Old/D.pm", "package Old::D;\n## use mutate\n1;\n" );
    is $told->( [ 'lib/A.pm (logical): two', $idle ] ),
      join( '; ',
        'invalid suppressions: lib/Old/D.pm:2: ## use mutate ends no open block',
        'suppress "lib/A.pm (logical): two" suppresses no mutant', $unused ),
      'every broken comment and every unused entry';
};

done_testing;
