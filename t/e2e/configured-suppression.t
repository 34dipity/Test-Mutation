use v5.36;
use Test2::V0;
use lib 't/e2e/lib', 't/lib';
use PhysicalPath;
use Fixture qw(run_fixture write_file);

my $project = PhysicalPath::temporary();
write_file( "$project/lib/Small.pm",
    "package Small;\nuse strict;\nuse warnings;\nsub next_one { return \$_[0] + 1 }\n1;\n" );
write_file( "$project/t/small.t",
    "use Test::More tests => 1;\nuse Small;\nis Small::next_one(2), 3, 'the next one';\n" );
my @entry = ( suppress => ['lib/Small.pm (arithmetic): the step is fixed'] );

sub measured (%settings) {
    my ($result) = run_fixture( $project, %settings );
    return { map { $_->{mutant}->mutator => $_ } $result->entries->@* };
}

subtest 'a run ignores the mutants of an entry and measures them without it' => sub {
    my $statuses = sub (@settings) {
        my $entries = measured(@settings);
        return { map { $_ => $entries->{$_}{status} } keys %$entries };
    };
    my %killed  = map { $_ => 'Killed' } qw(arithmetic return-value sub-body);
    my %ignored = ( %killed, arithmetic => 'Ignored' );
    is $statuses->(@entry), \%ignored, 'the entry before any verdict';
    is $statuses->(),       \%killed,  'no entry';
    is $statuses->(@entry), \%ignored, 'the entry after a stored verdict';
};

done_testing;
