use v5.36;
use Test2::V0;
use lib 't/e2e/lib', 't/lib';
use PhysicalPath;
use Fixture qw(run_fixture write_file);
use Test::Mutation::Merge;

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

subtest 'the detail of an ignored mutant names the setting or the comment that suppressed it' => sub {
    write_file( "$project/lib/Small.pm", <<'MODULE' );
package Small;
use strict;
use warnings;
sub next_one { return $_[0] + 1 }
sub previous { return $_[0] - 1 }    ## no mutate (arithmetic): the way back
sub double { return $_[0] * 2 }    ## no mutate (arithmetic)
1;
MODULE
    my ($result) = run_fixture( $project, @entry );
    is [ map { $_->{detail} } grep { $_->{status} eq 'Ignored' } $result->entries->@* ],
      [
        'suppressed by the setting suppress: the step is fixed',
        'suppressed by a comment: the way back',
        'suppressed by a comment'
      ],
      'an entry, a comment with a reason, and a comment without one';
};

subtest 'shards form one result when they share their entries' => sub {
    my $part = sub ( $number, @settings ) {
        my ($result) = run_fixture( $project, shard => "$number/2", cache => 0, @settings );
        return { name => "part$number", result => $result };
    };
    my $first   = $part->( 1, @entry );
    my $refusal = qr/measurement inputs differ from part1, rerun every shard with the same inputs/;
    like dies { Test::Mutation::Merge::merge( [ $first, $part->(2) ] ) }, $refusal, 'a shard without the entry';
    ok lives { Test::Mutation::Merge::merge( [ $first, $part->( 2, @entry ) ] ) }, 'a shard with the same entry';
};

done_testing;
