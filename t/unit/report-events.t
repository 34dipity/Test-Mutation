use v5.36;
use Config;
use Encode   ();
use Errno    ();
use JSON::PP ();
use POSIX    ();
use Test2::V0;
use Time::HiRes ();
use Test::Mutation::NativePath;
use Test::Mutation::Source;
use lib 't/contract/lib', 't/lib';
use Capability;
use PhysicalPath;
use Raised;
use Samples;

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
    local *Time::HiRes::time = sub { return 1_234.567_89 };
    $listen->( 'phase',        { name => 'build', time => 1 } );
    $listen->( 'resolved',     \%found );
    $listen->( 'copy_started', { project => '/project' } );
    ok !-e "$directory/new", 'the run writes nothing before the unmodified tests start';
    $listen->( 'phase', { name => 'baseline', time => 1 } );
    my ($first) = lines_and_times($path);
    is scalar @$first, 4, 'the earlier events come first';
    my $written = "caf\xc3\xa9/mutation.json";
    my $shown   = Encode::encode_utf8( Test::Mutation::NativePath::text($written) );
    $listen->( 'tick',           { time => 1 } );
    $listen->( 'phase',          { name => 'conclude', time => 1 } );
    $listen->( 'finished',       { total => 1, valid => 0, score => undef, counts => { Timeout => 1 } } );
    $listen->( 'finished',       { total => 2, valid => 1, score => 100,   counts => { Killed  => 1 } } );
    $listen->( 'report_written', { path => $written } );
    my ( $lines, $times ) = lines_and_times($path);
    is $times, [ (1_234.568) x 8 ], 'each line tells its time in seconds with three decimals';
    is $lines,
      [
        map { "$_\n" } '{"event":"phase","name":"build","time":T}',
        '{"event":"resolved","files":1,"mutants":2,"tests":3,"time":T}',
        '{"event":"copy_started","time":T}',
        '{"event":"phase","name":"baseline","time":T}',
        '{"event":"phase","name":"conclude","time":T}',
        '{"counts":{"Timeout":1},"event":"finished","time":T,"total":1,"valid":0}',
        '{"counts":{"Killed":1},"event":"finished","score":100,"time":T,"total":2,"valid":1}',
        qq({"event":"report_written","path":"$shown","time":T}),
      ],
      'the lines hold the plain facts that have a value, and a path in UTF-8';
};

subtest 'a line for a test or a mutant holds its verdict without its output or its source text' => sub {
    my $path   = "$directory/verdicts.jsonl";
    my $listen = Test::Mutation::Report::Events::listener( $path, 'verdicts.jsonl' );
    my $result = Samples::result( statuses => [qw(Killed Timeout)] );
    $listen->( 'phase',                      { name  => 'conclude' } );
    $listen->( 'baseline_test',              { test  => 't/a.t', passed => 1 } );
    $listen->( 'line_coverage_started',      { tests => 1 } );
    $listen->( 'line_coverage_test',         { test  => 't/a.t', passed => 0 } );
    $listen->( 'line_coverage_finished',     {} );
    $listen->( 'baseline_finished',          { tests    => 3, jobs => 2 } );
    $listen->( 'baseline_finished',          { failures => [ { test => 't/b.t', output => 'not ok 1' } ] } );
    $listen->( 'cache_verification_started', { token    => 'sample', mutants => ['000000000001'] } );
    $listen->( 'mutant_finished',            $_ ) for $result->entries->@*;
    my ($lines) = lines_and_times($path);
    is [ @$lines[ 1 .. $#$lines ] ],
      [
        map { "$_\n" } '{"event":"baseline_test","passed":true,"test":"t/a.t","time":T}',
        '{"event":"line_coverage_started","tests":1,"time":T}',
        '{"event":"line_coverage_test","passed":false,"test":"t/a.t","time":T}',
        '{"event":"line_coverage_finished","time":T}',
        '{"event":"baseline_finished","failures":[],"time":T}',
        '{"event":"baseline_finished","failures":["t/b.t"],"time":T}',
        '{"event":"cache_verification_started","mutants":["000000000001"],"time":T}',
        '{"duration":0.25,"event":"mutant_finished","id":"000000000001","line":1,"mutator":"arithmetic",'
          . '"path":"lib/Sample.pm","status":"Killed","test":"t/sample.t","time":T}',
        '{"duration":0.25,"event":"mutant_finished","id":"000000000002","line":2,"mutator":"arithmetic",'
          . '"path":"lib/Sample.pm","reason":"time-limit","status":"Timeout","time":T}',
      ],
      'each event has its own facts';
};

subtest 'a file that takes no line ends the run' => sub {
    my $path = "$directory/taken";
    mkdir $path or die "create $path: $!";
    my $begin   = [ phase => { name => 'baseline' } ];
    my $refused = Test::Mutation::Report::Events::listener( $path, 'reports/taken' );
    like Raised::message( sub { $refused->(@$begin) } ), qr{\Acannot write reports/taken: .}, 'no file opens';
    Capability::has( 'posix-processes', $Config{d_mkfifo}, 'the platform offers no named pipe' ) or return;
    my $made   = POSIX::mkfifo( "$directory/pipe", oct '600' ) or die "mkfifo: $!";
    my $opened = sysopen my $reader, "$directory/pipe", POSIX::O_RDONLY | POSIX::O_NONBLOCK or die "open the pipe: $!";
    my $listen = Test::Mutation::Report::Events::listener( "$directory/pipe", 'reports/pipe' );
    $listen->(@$begin);
    close $reader or die "close the pipe: $!";
    local $SIG{PIPE} = 'IGNORE';
    my $broken = do { local $! = Errno::EPIPE; "$!" };
    is Raised::message( sub { $listen->( finished => {} ) } ), "cannot write reports/pipe: $broken", 'a line is lost';
};

subtest 'the documentation names each event and the facts of its line' => sub {
    my $source = Test::Mutation::Source::read_bytes( $INC{'Test/Mutation/Report/Events.pm'} );
    my $path   = "$directory/documented.jsonl";
    my $listen = Test::Mutation::Report::Events::listener( $path, 'documented.jsonl' );
    my %sample = ( Samples::result( statuses => ['Timeout'] )->entries->[0]->%*, name => 'conclude', path => 'out' );
    @sample{qw(by test passed files mutants tests total valid score counts)} = (1) x 10;
    $listen->( $_, \%sample ) for $source =~ /^[ ]{4}(\w+)[ ]+=>[ ](?:_given|\\&_)/mg;
    my @lines      = map { JSON::PP::decode_json($_) } split /\n/, Test::Mutation::Source::read_bytes($path);
    my %written    = map { ( $_->{event} => join q{ }, sort keys %$_ ) } @lines;
    my %text       = $source =~ /^=item[ ]C<(\w+)>\n\n(.+)$/mg;
    my %documented = map { ( $_ => join q{ }, sort qw(event time), $text{$_} =~ /C<(\w+)>/g ) } keys %text;
    is \%documented, \%written, 'an entry stands for each event and holds its facts';
};

done_testing;
