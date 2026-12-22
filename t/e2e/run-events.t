use v5.36;
use Test2::V0;
use Cpanel::JSON::XS ();
use lib 't/contract/lib', 't/e2e/lib', 't/lib';
use Fixture qw(write_file);
use PhysicalPath;
use World;

my $project = PhysicalPath::temporary();
my $path    = "$project/out/events.jsonl";
write_file( "$project/lib/Totals.pm", "package Totals;\nsub sum { return \$_[0] + \$_[1] }\n1;\n" );
write_file( "$project/t/sum.t",       "use Test::More tests => 1;\nuse Totals;\nis Totals::sum(4, 1), 5;\n" );

sub measured (@options) {
    return World::observe( [ 'run', '--report-dir', 'out', '--format', 'json', @options ], cwd => $project );
}

sub events () {
    open my $file, '<:raw', $path or die "open $path: $!";
    my @events = map { Cpanel::JSON::XS::decode_json($_) } readline $file;
    close $file or die "close $path: $!";
    return @events;
}

subtest 'a run writes its events beside its reports when asked' => sub {
    is measured()->{exit}, 0, 'a run without the setting';
    ok !-e $path, 'which writes no event';
    my $run = measured( '--events', '--no-cache' );
    is [ $run->@{qw(exit stdout)} ], [ 0, "Reports: out/mutation.json\n" ], 'a run with the setting';
    like $run->{stderr}, qr/^3 mutants in 1 file, 1 test$/m, 'which still shows its progress';
    ok -e $path, 'and adds the file' or return;
    my @events = events();
    is [ map { $_->{name} || $_->{event} } @events ],
      [
        qw(resolve analyze plan resolved acquire build copy_started copy_finished baseline baseline_test),
        qw(baseline_finished mutants mutant_finished mutant_finished mutant_finished conclude release finished),
        'report_written'
      ],
      'the events in the order of the run';
    is [ map { $_->{status} || $_->{path} || () } @events ], [ ('Killed') x 3, 'out/mutation.json' ],
      'each mutant has its verdict, and the last line names the report';
};

done_testing;
