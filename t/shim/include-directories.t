use strict;
use warnings;
use Test::More;
use lib 't/shim/lib';
use ShimHarness qw(all_records lib_dir project record_files run_bare run_perl write_file);

my $root   = project();
my $source = write_file( "$root/lib/Listed.pm", "package Listed; sub value { return 1 } 1;\n" );
write_file( "$root/extra/Discovered.pm", "package Discovered; sub value { return 2 } 1;\n" );
write_file( "$root/spec",                "includes\t1\ntrace\t0\ntarget\t$source\t$source\n" );
write_file( "$root/probe.pl",            <<'PERL' );
BEGIN { unshift @INC, sub { return }, 'lib', 'lib' }
sub included {
    my ($name) = glob 'records/*.inc';
    return () unless defined $name;
    open my $file, '<', $name or die "open $name: $!";
    my @paths = map { chomp; pack 'H*', $_ } <$file>;
    close $file or die "close $name: $!";
    return @paths;
}
print "at startup=", scalar(included()), "\n";
require Listed;
my @before = included();
lib->import('extra');
push @INC, 'after-duplicate';
{
    local $\ = "application output marker\n";
    require Discovered;
    die 'the application output separator changed' if $\ ne "application output marker\n";
}
my @after = included();
my %times;
$times{$_}++ for @after;
my %before = map { $_ => 1 } @before;
print "new=", join(',', grep { !$before{$_} } @after), "\n";
print "lib=", $times{"$ENV{PROJECT}/lib"} || 0, " extra=", $times{"$ENV{PROJECT}/extra"} || 0, " empty=", $times{q{}} || 0, "\n";
print "result=", Listed::value() + Discovered::value(), "\n";
PERL
my $ran = run_perl(
    root => $root,
    env  => { TEST_MUTATION_SPEC => "$root/spec", TEST_MUTATION_RECORD => "$root/records", PROJECT => $root },
    args => [ '-I' . lib_dir(), '-MTest::Mutation::Shim', 'probe.pl' ]
);
is $ran->{status}, 0, 'library discovery preserves the program' or diag $ran->{stderr};
like $ran->{stdout}, qr/^at startup=[1-9]\d*$/m, 'the initial include paths exist before the first dynamic require';
like $ran->{stdout}, qr/^new=\Q$root\/extra,$root\/after-duplicate\E$/m,
  'a later require captures a library added since activation';
like $ran->{stdout}, qr/^lib=1 extra=1 empty=0$/m, 'paths are absolute and unique across loads and coderefs';
like $ran->{stdout}, qr/^result=3$/m,              'both modules ran';
is_deeply [ grep { $_->[0] eq 'error' } @{ all_records($root) } ], [], 'recording includes completed successfully';

subtest 'the decoder of a Windows path loads through the hook without starting another conversion' => sub {
    my $area = project();
    write_file( "$area/convert.pl", <<'PERL' );
use strict;
use warnings;
use Cwd ();
use File::Spec::Win32 ();
use lib ();
use Test::Mutation::Shim ();
use Test::Mutation::Windows::LexicalPath ();
my @library = @INC;
my $convert = \&Test::Mutation::Shim::_windows_include_path;
my $started = 0;
no warnings qw(once redefine);
local $^O = 'MSWin32';
local $INC{'Win32.pm'} = __FILE__;
local *Win32::GetACP = sub { return 1252 };
local *Cwd::getcwd = sub { return 'Q:\project' };
local *Cwd::getdcwd = sub { return };
local *Test::Mutation::Shim::_windows_include_path = sub {
    die "a conversion started inside another one\n" if $started++;
    my $path = $convert->(@_);
    $started = 0;
    return $path;
};
@INC = ('Q:/plain');
Test::Mutation::Shim::activate({ includes => 1, targets => [] }, 'records');
push @INC, "Q:\\caf\xe9", @library;
require Text::Tabs;
PERL
    my $converted = run_bare( root => $area, args => [ '-I' . lib_dir(), 'convert.pl' ] );
    is_deeply [ @{$converted}{qw(status stderr)} ], [ 0, q{} ], 'the program loads its module';
    my ($list) = record_files( "$area/records", qr/\.inc\z/ );
    open my $in, '<:raw', $list or die "read include list: $!";
    chomp( my @names = <$in> );
    close $in or die "close include list: $!";
    is scalar( grep { $_ eq unpack 'H*', "Q:/caf\xe9" } @names ), 1, 'the list names the directory once';
};

subtest 'the list holds the bytes of a directory that the program names in characters' => sub {
    my $area = project();
    write_file( "$area/record.pl", <<'PERL' );
use strict;
use warnings;
use Cwd ();
use lib ();
use Test::Mutation::Shim ();
require Win32 if $^O eq 'MSWin32';
local $^O = 'linux';
utf8::upgrade( my $letters = "caf\x{e9}" );
@INC = ( $letters, "\x{65e5}", "caf\xe9" );
Test::Mutation::Shim::activate({ includes => 1, targets => [] }, 'records');
print unpack 'H*', Cwd::getcwd() . '/';
PERL
    my $recorded = run_bare( root => $area, args => [ '-I' . lib_dir(), 'record.pl' ] );
    is $recorded->{stderr}, q{}, 'no warning reaches the program';
    my ($list) = record_files( "$area/records", qr/\.inc\z/ );
    open my $in, '<:raw', $list or die "read include list: $!";
    chomp( my @names = <$in> );
    close $in or die "close include list: $!";
    my @expected = map { "$recorded->{stdout}$_" } qw(636166c3a9 e697a5 636166e9);
    is_deeply \@names, \@expected, 'Perl opens each directory by the listed bytes';
};

my $failing = project();
write_file( "$failing/fail.pl", <<'PERL' );
use Test::Mutation::Shim ();
mkdir "records/$$.inc" or die "create obstacle: $!";
Test::Mutation::Shim::activate({ includes => 1, targets => [] }, 'records');
PERL
my $failed = run_perl( root => $failing, args => [ '-I' . lib_dir(), 'fail.pl' ] );
is $failed->{status}, 0, 'the test can finish when the include list cannot be opened';
my @error = grep { $_->[0] eq 'error' } @{ all_records($failing) };
like $error[0][2], qr/^cannot record includes:/, 'the include write failure reaches the process record';
my $closing = project();
write_file( "$closing/close.pl", <<'PERL' );
use strict;
use warnings;
our $observing;
BEGIN {
    *CORE::GLOBAL::close = sub (;*) {
        my $closed = CORE::close($_[0]);
        return $closed unless $observing;
        $! = 5;
        return 0;
    };
}
use Cwd ();
use Test::Mutation::Shim ();
$observing = 1;
Test::Mutation::Shim::activate({ includes => 1, observe => 1, targets => [] }, 'records');
$observing = 0;
PERL
my $unclosed = run_perl( root => $closing, args => [ '-I' . lib_dir(), 'close.pl' ] );
is $unclosed->{status}, 0, 'a close error is recorded without stopping the measured program';
my @closing = grep { $_->[0] eq 'error' } @{ all_records($closing) };
like $closing[0][2], qr/^cannot close includes: /, 'a failed include-list close is observable';
done_testing;
