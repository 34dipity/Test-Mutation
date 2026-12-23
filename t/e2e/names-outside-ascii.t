use v5.36;
use Test2::V0;
use Encode     ();
use File::Temp ();
use lib 't/e2e/lib', 't/lib';
use Fixture qw(ran run_fixture statuses write_file);
use Test::Mutation::NativePath;

my $name    = "sm\xc3\xb8r";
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
    write_file( "$root/lib/$name/Menu.pm", "package Menu;\nsub twice { return \$_[0] * 2 }\n1;\n" );
    write_file( "$root/t/twice.t",         "use Test::More tests => 1;\nuse Menu;\nis Menu::twice(3), 6, 'twice';\n" );
    write_file( "$root/mutation.toml",
        qq{lib = ["lib/$letters"]\nreport-dir = "out-$letters"\ncache-dir = "kept-$letters"\nformat = ["json"]\n} );
    ran( 0, $root, 'run' ) for 1 .. 2;
    is [ map { -d "$root/$_-$name" ? 1 : 0 } qw(out kept) ], [ 1, 1 ], 'the reports and the cache are in the project';
    opendir my $entries, $parent or die "open $parent: $!";
    is [ grep { !/\A[.]+\z/ } readdir $entries ], [$name], 'and nothing is beside it';
};

subtest 'every command finds the file of a survivor and shows its letters' => sub {
    my $weak = "use Test::More tests => 1;\nrequire '$name.pm';\nok Cafe::twice(2), 'true';\n";
    my $root = project( "t/$name.t" => $weak );
    my $file = qr{lib/\Q$letters\E[.]pm};
    my ($id) = ran( 0, $root, 'run' )->{stdout} =~ /^  ([0-9a-f]{12})  $file:2:26  .*\[Survived\]$/m;
    ok defined $id, 'the first report shows the survivor' or return;
    my $saved = 'mutation-report/mutation.json';
    for my $words (
        [ 'report', $saved, '--compare', $saved ],
        [ 'run',    '--undetected' ],
        [ 'run',    '--mutant', $id ],
        [ 'run',    "lib/$name.pm" ],
        [ 'list',   "lib/$name.pm" ],
        [ 'show',   $id ],
      )
    {
        like ran( 0, $root, @$words )->{stdout}, qr/$id [| ]+$file:2:26 /, "$words->[0] shows the survivor";
    }
    write_file( "$root/product.pl", "require '$name.pm';\nprint Cafe::twice(6);\n" );
    is ran( 0, $root, 'exec', $id, '--', $^X, '-Ilib', 'product.pl' )->{stdout}, 3, 'exec runs the change';
};

subtest 'each way to choose mutants knows the file' => sub {
    my $root = project(
        "t/$name.t"     => "use Test::More tests => 1;\nrequire '$name.pm';\nok Cafe::twice(2), 'true';\n",
        'mutation.toml' => qq{suppress = ["lib/$letters.pm (return-value): fixed"]\n},
    );
    my $survivor = qr{^  [0-9a-f]{12}  lib/\Q$letters\E[.]pm:2:26  .*\[Survived\]$}m;
    my $placed   = ran( 0, $root, 'run', '--in-place', '--no-cache' )->{stdout};
    like $placed, $survivor,                                         'a test in the project loads the change';
    like $placed, qr/^3 mutants: 1 killed, 1 survived, 1 ignored$/m, 'an entry of the configuration covers one mutant';
    ran( 0, $root, 'run', '--shard', "$_/2", '--report-dir', "part-$_", '--format', 'json' ) for 1, 2;
    ran( 0, $root, 'merge', map { "part-$_/mutation.json" } 1, 2 );
    like ran( 0, $root, 'run', '--undetected' )->{stdout}, $survivor, 'the survivor of a merged report runs again';
};

subtest 'an argument that Perl decodes names the same file' => sub {
    my $root = File::Temp::tempdir( CLEANUP => 1 ) . "/$name";
    write_file( "$root/lib/$name.pm", "package Cafe;\nsub twice { return \$_[0] * 2 }\n1;\n" );
    write_file( "$root/t/twice.t",    "use Test::More tests => 1;\nrequire '$name.pm';\nok Cafe::twice(2);\n" );
    local $ENV{PERL_UNICODE} = 'A';
    like ran( 0, $root, 'list', "lib/$name.pm" )->{stdout}, qr/^3 mutants$/m, 'the file has its mutants';
};

subtest 'a failing original test shows the letters of its name and its output' => sub {
    my $words = "\xe6\x97\xa5\xe6\x9c\xac";
    my $root  = project( "t/$name.t" => "use Test::More tests => 1;\nfail '$words';\n" );
    my $run   = ran( 3, $root, 'run' );
    like $run->{stdout}, qr{^  t/\Q$letters\E[.]t$}m,  'the name';
    like $run->{stdout}, qr/^    not ok 1 - $words$/m, 'the output';
};

done_testing;
