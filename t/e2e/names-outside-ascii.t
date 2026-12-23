use v5.36;
use Test2::V0;
use Encode     ();
use File::Temp ();
use lib 't/e2e/lib', 't/lib';
use Fixture qw(ran run_fixture statuses write_file);
use Test::Mutation::NativePath;

my $name    = "caf\xc3\xa9";
my $letters = Encode::encode_utf8( Test::Mutation::NativePath::text($name) );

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

subtest 'the configuration file names the directories of a project' => sub {
    my $parent = File::Temp::tempdir( CLEANUP => 1 );
    my $root   = "$parent/$name";
    write_file( "$root/lib/$name/Cafe.pm", "package Cafe;\nsub twice { return \$_[0] * 2 }\n1;\n" );
    write_file( "$root/t/twice.t",         "use Test::More tests => 1;\nuse Cafe;\nis Cafe::twice(3), 6, 'twice';\n" );
    write_file( "$root/mutation.toml",
        qq{lib = ["lib/$letters"]\nreport-dir = "out-$letters"\ncache-dir = "kept-$letters"\nformat = ["json"]\n} );
    ran( 0, $root, 'run' ) for 1 .. 2;
    is [ map { -d "$root/$_-$name" ? 1 : 0 } qw(out kept) ], [ 1, 1 ], 'the reports and the cache are in the project';
    opendir my $entries, $parent or die "open $parent: $!";
    is [ grep { !/\A[.]+\z/ } readdir $entries ], [$name], 'and nothing is beside it';
};

done_testing;
