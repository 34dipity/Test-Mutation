use v5.36;
use Test2::V0;
use Time::HiRes ();
use lib 't/lib';
use PhysicalPath;

my $directory = PhysicalPath::temporary();

sub lines_and_times ($path) {
    open my $file, '<:raw', $path or die "open $path: $!";
    my @lines = readline $file;
    close $file or die "close $path: $!";
    my @times = map { /"time":([0-9]+(?:[.][0-9]{1,3})?)[,\}]/ ? $1 : 0 } @lines;
    return ( [ map { s/"time":[0-9.]+/"time":T/r } @lines ], \@times );
}

subtest 'the file holds one line of JSON for each event of the run' => sub {
    my $loaded = eval { require Test::Mutation::Report::Events };
    ok $loaded, 'the module loads' or return;
    my $path   = "$directory/new/reports/events.jsonl";
    my $listen = Test::Mutation::Report::Events::listener( $path, 'reports/events.jsonl' );
    my %found  = ( mutants => 2, files => 1, tests => 3 );
    is "$found{mutants}, $found{files}, $found{tests}", '2, 1, 3', 'the display prints the counts first';
    my $began = Time::HiRes::time();
    $listen->( 'phase',        { name => 'build', time => 1 } );
    $listen->( 'resolved',     \%found );
    $listen->( 'copy_started', { project => '/project' } );
    ok !-e "$directory/new", 'the run writes nothing before the unmodified tests start';
    $listen->( 'phase', { name => 'baseline', time => 1 } );
    my ($first) = lines_and_times($path);
    is scalar @$first, 4, 'the earlier events come first';
    $listen->( 'tick',           { time => 1 } );
    $listen->( 'baseline_test',  { test => 't/a.t', passed => 1 } );
    $listen->( 'finished',       { total => 1, valid => 0, score => undef, counts => { Timeout => 1 } } );
    $listen->( 'finished',       { total => 2, valid => 1, score => 100,   counts => { Killed  => 1 } } );
    $listen->( 'report_written', { path => 'reports/mutation.json' } );
    my ( $lines, $times ) = lines_and_times($path);
    is scalar( grep { $_ < $began - 1 || $_ > Time::HiRes::time() + 1 } @$times ), 0, 'each line tells its time';
    is $lines,
      [
        map { "$_\n" } '{"event":"phase","name":"build","time":T}',
        '{"event":"resolved","files":1,"mutants":2,"tests":3,"time":T}',
        '{"event":"copy_started","time":T}',
        '{"event":"phase","name":"baseline","time":T}',
        '{"counts":{"Timeout":1},"event":"finished","time":T,"total":1,"valid":0}',
        '{"counts":{"Killed":1},"event":"finished","score":100,"time":T,"total":2,"valid":1}',
        '{"event":"report_written","path":"reports/mutation.json","time":T}',
      ],
      'the lines hold the plain facts that have a value';
};

done_testing;
