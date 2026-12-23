use v5.36;
use Test2::V0;
use File::Temp ();
use lib 't/e2e/lib', 't/lib';
use Fixture qw(run_fixture statuses write_file);

my $name = "caf\xc3\xa9";

sub project (%files) {
    my $root = File::Temp::tempdir( CLEANUP => 1 );
    write_file( "$root/lib/$name.pm", "package Cafe;\nsub twice { return \$_[0] * 2 }\n1;\n" );
    write_file( "$root/t/$name.t",
        "use Test::More tests => 1;\nrequire '$name.pm';\nis Cafe::twice(3), 6, 'twice';\n" );
    write_file( "$root/$_", $files{$_} ) for sort keys %files;
    return $root;
}

subtest 'a second run reuses the results of the first one' => sub {
    my $root = project();
    my ($before) = run_fixture($root);
    my $after;
    is dies { ($after) = run_fixture($root) }, undef,             'the run opens each stored name' or return;
    is statuses($after),                       statuses($before), 'the verdicts agree with the first run';
    is [ $after->reused, $after->stats->{baseline_tests} ], [ scalar $before->entries->@*, 0 ],
      'every verdict and the original test come from the cache';
};

done_testing;
