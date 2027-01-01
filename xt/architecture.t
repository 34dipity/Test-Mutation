use v5.36;
use Test2::V0;
use lib 't/lib', 'xt/lib';
use List::Util qw(sum0);
use TOML::Tiny ();
use Architecture;
use Gate;
use Library;

subtest 'the gate rejects no way in which a source names a module of the library' => sub {
    my $source = <<'PERL';
package Example::Caller;
use Example::Loaded;
require Example::Required;
my $value  = Example::Called::result();
my $object = Example::Built->new;
my $type   = InstanceOf ['Example::Typed'];
my $text   = <<'TEXT';
print Example::Written::line();
TEXT
my $own = Example::Caller::helper();
# A comment names Example::Unloaded.
1;

=head1 NAME

Example::Documented

=cut
PERL
    my @modules = map { "Example::$_" } qw(Built Called Caller Documented Loaded Required Typed Unloaded Written);
    is Architecture::dependencies( $source, \@modules ),
      [ map { "Example::$_" } qw(Built Called Loaded Required Typed Written) ],
      'a load, a call, a class, a type, and a text count, and the source itself, a comment, and the documentation do not';
    is Architecture::dependencies(
        "package Example;\nExample::Store::History::record();\nExample::Store::open();\nOther::Store::open();\n",
        [ 'Example', 'Example::Store', 'Example::Store::History' ] ),
      [ 'Example::Store', 'Example::Store::History' ],
      'a name belongs to the longest module that it begins with, and a name of another library to none';
    my @tool = ( 'Example::Tool', 'Example::Tool::Report' );
    is Architecture::dependencies( "package Example::Tool::Report;\nmy \$name = 'Example::Tool';\n", \@tool ), [],
      'a text that names the root of the library alone names the product';
    is Architecture::dependencies( "package Example::Tool::Report;\nExample::Tool::run();\n", \@tool ),
      ['Example::Tool'], 'code that names the root names the module';
};

subtest 'the gate rejects no way in which a source names a module outside the library' => sub {
    my $source = <<'PERL';
package Example::Core;
use v5.36;
use strict;
use experimental::signatures;
use POSIX ();
use List::Util qw(max first);
use Scalar::Util 'blessed';
use Encode;
use Fcntl qw(:flock SEEK_SET);
use Types::Standard qw(Int);
use Example::Other qw(Shape);
use parent -norequire, 'Storable';
use constant LIMIT => 'Ten';
use if $wide, 'Win32';
use if $^O eq 'linux', Encode::Guess => qw(ascii);
use threads;
use Getopt::Long @options;
require Carp;
my $now  = Time::HiRes::time();
my $page = PPI::Document->new( \$code );
my $rows = DBI->connect($name);
my $kept = $Data::Dumper::Sortkeys;
my $text = 'print Text::Wrap::wrap(1)';
my $own  = Example::Core::helper() + Example::Other::value() + $self->SUPER::value();
my $fits = Int->check($now) && Shape->check($page) && POSIX::ceil($now);
PERL
    is Architecture::externals( $source, [ 'Example::Core', 'Example::Other' ] ),
      [
        qw(Carp DBI Data::Dumper::Sortkeys Encode Encode::Guess::ascii Fcntl Fcntl::SEEK_SET Getopt::Long),
        qw(List::Util::first List::Util::max POSIX::ceil PPI::Document Scalar::Util::blessed Storable),
        qw(Time::HiRes::time Types::Standard::Int Win32 threads),
      ],
      'each name that a load takes, or the module when it takes all, and a parent, a call, a class, and a variable count';
};

subtest 'the gate rejects each effect in a source' => sub {
    my $source = <<'PERL';
package Example::Core;
open my $handle, '<', $path;
my @lines = <$handle>;
print {$handle} $text;
my $exists = -e $path;
my $home   = $ENV{HOME};
my $now    = time;
my $output = `ls`;
my $child  = fork;
my $number = rand 6;
my $name   = $0;
local $SIG{ALRM} = sub { };
my $value = eval "1 + $number";
require $path;
$SIG{__WARN__} = sub { };
my $listed = qx{ls};
print STDERR $text;
local $| = 1;
local ( $,, $\ ) = ( q{,}, "\n" );
my $later = CORE::time();
my $built = CORE::eval $text;
my $shell = $main::ENV{SHELL} || $::ENV{COMSPEC};
my $draw  = \&CORE::rand;
PERL
    is Architecture::effects($source),
      [
        'line 2: open (file)',
        'line 3: <$handle> (file)',
        'line 4: print (stream)',
        'line 5: -e (file)',
        'line 6: %ENV (environment)',
        'line 7: time (clock)',
        'line 8: `ls` (process)',
        'line 9: fork (process)',
        'line 10: rand (chance)',
        'line 11: $0 (environment)',
        'line 12: %SIG (process)',
        'line 13: eval (code)',
        'line 14: require (code)',
        'line 15: %SIG (process)',
        'line 16: qx{ls} (process)',
        'line 17: print (stream)',
        'line 17: STDERR (stream)',
        'line 18: $| (stream)',
        'line 19: $, (stream)',
        'line 19: $\ (stream)',
        'line 20: CORE::time (clock)',
        'line 21: CORE::eval (code)',
        'line 22: %main::ENV (environment)',
        'line 22: %main::ENV (environment)',
        'line 23: &CORE::rand (chance)',
      ],
      'a function, a variable, an operator, and code that the source computes while it runs';
    is Architecture::effects(<<'PERL'), [], 'a name in another role and a hook that ends with its scope are no effect';
package Example::Core;
use open qw(:std :utf8);
sub close ($self) { return $self->{handle}->close }
my %table = ( open => 1, time => 2 );
my $value = $table{print} + $record->time + Example::Clock::time() + main::time() + $main::LIMIT;
my $safe  = eval { compute() };
my $text  = sprintf '%s', join q{,}, sort keys %table;
my $sum   = do { 1 + 2 };
require Example::Other;
require 5.036;
local $SIG{__WARN__} = sub { };
local $SIG{__DIE__}  = sub { };
# A comment names open and %ENV.
PERL
};

subtest 'the gate rejects state that the subs of a source share' => sub {
    my $source = <<'PERL';
package Example::Core;
my %CACHE;
my $COUNT = 0;
my @SEEN;
our $LEVEL = 1;
my $TABLE = { one => 1 };
my $LIMIT = 10;
$TABLE->{two} = 2;
$LIMIT++ for keys %$TABLE;
sub remember ($key) { return $CACHE{$key} //= compute($key) }
sub count           { $COUNT++; return --$COUNT }
sub mark ($name)    { push @SEEN, $name; return }
sub deeper          { local $LEVEL = $LEVEL + 1; return inner() }
sub extend ($key)   { $TABLE->{$key} = 1; delete $CACHE{$key}; return }
sub both            { ( $COUNT, my $rest ) = ( 1, 2 ); return $rest }
sub memo            { state $value = compute(); return $value }
sub tune            { local $Data::Dumper::Indent = 1; return render() }
sub read ($key) { my %copy = %CACHE; my $local = $LIMIT; $local++; return $TABLE->{$key} + $local + $COUNT }
for my $depth ( 1, 2 ) { my $index = $depth; }
sub climb ($limit)  { my ( $index, $depth ) = ( 1, 2 ); $index++; $depth = $limit; return $index }
my $each = sub ($COUNT) { $COUNT++; return $COUNT };
{ my $NEXT = 0; sub next_id { return $NEXT++ } }
sub reset_level     { our $LEVEL = 0; return }
sub shadowed        { $COUNT++; { my $COUNT = 0; $COUNT++ } return $COUNT }
sub declared_later  { $COUNT++; my $COUNT = 1; return ++$COUNT }
sub taken_first     { my $COUNT = $COUNT++; return $COUNT }
sub enclosed        { my $COUNT = 0; { $COUNT++ } return sub { return ++$COUNT } }
sub filled          ( $COUNT, $next = ++$COUNT ) { return $next }
sub each_one        { for my $COUNT ( 1, 2 ) { $COUNT++ } return }
sub up_to           { for ( my $COUNT = 0; $COUNT < 3; $COUNT++ ) { } return ++$COUNT }
sub asked           { if ( my $COUNT = shift ) { $COUNT++ } else { $COUNT-- } return --$COUNT }
sub alias           { our $ALIAS; $ALIAS = 1; return }
sub gather ($key)   { push @{ $CACHE{$key} }, 1; @{ $TABLE->{list} } = (); return \$COUNT }
sub empty ($key)    { $CACHE{$key}->@* = (); push( @SEEN, $COUNT ); @$TABLE{qw(a b)} = ( 1, 2 ); return }
sub rewrite         { $LEVEL =~ s/1/2/; $LIMIT =~ tr/0/1/; return $COUNT =~ s/1/2/r . ( $COUNT =~ /1/ ) }
sub lowered ($text) { local $_ = $text; $_ = lc; return $_ }
PERL
    is Architecture::shared_state($source),
      [
        'line 10: %CACHE',
        'line 11: $COUNT',
        'line 11: $COUNT',
        'line 12: @SEEN',
        'line 13: $LEVEL',
        'line 14: $TABLE',
        'line 14: %CACHE',
        'line 15: $COUNT',
        'line 16: $value',
        'line 17: $Data::Dumper::Indent',
        'line 22: $NEXT',
        'line 23: $LEVEL',
        'line 24: $COUNT',
        'line 25: $COUNT',
        'line 26: $COUNT',
        'line 30: $COUNT',
        'line 31: $COUNT',
        'line 32: $ALIAS',
        'line 33: %CACHE',
        'line 33: $TABLE',
        'line 34: %CACHE',
        'line 34: @SEEN',
        'line 34: $TABLE',
        'line 35: $LEVEL',
        'line 35: $LIMIT',
      ],
      'each change that a sub makes counts, and a change while the source loads or of its own variable counts as none';
    ok no_warnings { Architecture::shared_state($source) },
      'a variable of Perl itself needs no declaration in the source';
};

subtest 'the gate rejects no reading of a source that its rules judge' => sub {
    my $source = <<'PERL';
package Example::Core;
use List::Util;
my $COUNT = 0;
BEGIN { $COUNT = 1 }
sub now   { return time }
sub other { $COUNT++; return Example::Other::value() }
PERL
    is Architecture::facts( $source, [ 'Example::Core', 'Example::Other' ] ),
      {
        uses    => ['Example::Other'],
        outside => ['List::Util'],
        effects => ['line 5: time (clock)'],
        state   => ['line 6: $COUNT'],
        subs    => 2,
      },
      'one reading holds the modules, the effects, the shared state, and the number of subs';
};

sub facts (%fact) {
    return { uses => [], outside => [], effects => [], state => [], %fact };
}

subtest 'the gate rejects a module outside the map, an outward dependency, and an impure core' => sub {
    my %layer = (
        core => {
            uses    => ['core'],
            pure    => 1,
            outside => ['List::Util'],
            modules => [ 'Example::Core', 'Example::Gone', 'Example::Twice' ]
        },
        adapter => { uses => [ 'core', 'adapter' ], modules => [ 'Example::Adapter', 'Example::Twice' ] },
    );
    my %library = (
        'Example::Adapter' =>
          facts( uses => ['Example::Core'], outside => ['Time::HiRes'], effects => ['line 2: time (clock)'] ),
        'Example::Core' => facts(
            uses    => ['Example::Adapter'],
            outside => [ 'List::Util::max', 'Time::HiRes' ],
            effects => ['line 3: open (file)'],
            state   => ['line 8: %CACHE']
        ),
        'Example::Lost'  => facts(),
        'Example::Twice' => facts(),
    );
    is Architecture::violations( { layer => \%layer }, \%library ),
      [
        'Example::Core holds the effect open (file) at line 3',
        'Example::Core names Time::HiRes outside the library',
        'Example::Core shares the state %CACHE at line 8',
        'Example::Core uses Example::Adapter from core into adapter',
        'Example::Gone stands in the map and not in the library',
        'Example::Lost has no layer',
        'Example::Twice stands in the layers adapter and core',
      ],
      'each finding names its module, and an adapter may hold effects and use the core';
    my $pure = { 'Example::Core' => facts( outside => ['List::Util::max'] ) };
    $layer{core}{modules} = ['Example::Core'];
    is Architecture::violations( { layer => { core => $layer{core} } }, $pure ), [],
      'a pure module that names an admitted module outside the library passes';
};

subtest 'the gate rejects a departure outside the list of the map, and a listed one that is gone' => sub {
    my %layer = (
        core    => { uses => ['core'], pure => 1, outside => [], modules => ['Example::Core'] },
        adapter => { uses => [ 'core', 'adapter' ], modules => ['Example::Adapter'] },
    );
    my @opens   = ( 'line 3: open (file)', 'line 9: open (file)' );
    my %library = (
        'Example::Adapter' => facts(),
        'Example::Core'    => facts( uses => ['Example::Adapter'], effects => \@opens ),
    );
    my $listed = sub (%departure) {
        my @departures = ( { module => 'Example::Core', until => 'the shell reads the file', %departure } );
        return Architecture::violations( { layer => \%layer, departure => \@departures }, \%library );
    };
    is $listed->( findings => [ 'holds the effect open (file)', 'uses Example::Adapter' ] ), [],
      'a listed finding passes at every line where it stands';
    is $listed->( findings => [ 'holds the effect open (file)', 'shares the state %CACHE' ] ),
      [
        'Example::Core shares the state %CACHE in the map and no longer in the source',
        'Example::Core uses Example::Adapter from core into adapter',
      ],
      'a finding outside the list fails, and a listed finding that is gone fails';
    is $listed->( until => q{}, findings => [ 'holds the effect open (file)', 'uses Example::Adapter' ] ),
      ['Example::Core lists departures and names nothing that ends them'], 'a departure states what ends it';
    my @twice = ( 'holds the effect open (file)', 'holds the effect open (file)', 'uses Example::Adapter' );
    is $listed->( findings => \@twice ), ['Example::Core holds the effect open (file) stands twice in the map'],
      'a departure stands once';
};

subtest 'the gate rejects an admission of the map that no module needs' => sub {
    my %core = (
        uses    => ['core'],
        pure    => 1,
        outside => [ 'List::Util::max', 'List::Util::sum' ],
        only    => { 'Example::Parser' => [ 'PPI', 'Carp' ], 'Example::Gone' => ['DBI'] },
        modules => [ 'Example::Core', 'Example::Parser' ],
    );
    my %library = (
        'Example::Core'   => facts( outside => [ 'List::Util::max', 'PPI::Document' ] ),
        'Example::Parser' => facts( outside => [ 'List::Util::max', 'PPI::Document' ] ),
    );
    is Architecture::violations( { layer => { core => \%core } }, \%library ),
      [
        'Example::Core names PPI::Document outside the library',
        'core admits Carp for Example::Parser, which names no such module',
        'core admits DBI for Example::Gone, which names no such module',
        'core admits List::Util::sum, and no module names it',
      ],
      'an admission for one module holds for that module alone, and a module needs each admission';
};

subtest 'the gate rejects a module that reaches a finding as one that keeps the rules' => sub {
    my @core  = map { "Example::$_" } qw(Clean Loop Outward Reads Ring Through);
    my %layer = (
        core    => { uses => ['core'], pure => 1, outside => [], modules => \@core },
        adapter => { uses => [ 'core', 'adapter' ], modules => ['Example::Adapter'] },
    );
    my %library = (
        'Example::Adapter' => facts(),
        'Example::Clean'   => facts(),
        'Example::Loop'    => facts( uses    => ['Example::Ring'] ),
        'Example::Outward' => facts( uses    => ['Example::Adapter'] ),
        'Example::Reads'   => facts( effects => ['line 3: open (file)'] ),
        'Example::Ring'    => facts( uses    => [ 'Example::Clean', 'Example::Loop' ] ),
        'Example::Through' => facts( uses    => [ 'Example::Clean', 'Example::Reads' ] ),
    );
    is Architecture::kept( { layer => \%layer }, \%library ), [ 'Example::Clean', 'Example::Loop', 'Example::Ring' ],
      'a pure module keeps the rules when neither it nor a module that it reaches holds a finding';
};

subtest 'the gate rejects a count of subs that differs from the ceiling of a layer' => sub {
    my $judged = sub ($ceiling) {
        my @shell = ( 'Example::Run', 'Example::Select' );
        my %layer = (
            core  => { uses => ['core'], pure => 1, outside => [], modules => ['Example::Core'] },
            shell => { uses => [ 'core', 'shell' ], subs => $ceiling, modules => \@shell },
        );
        my %library = (
            'Example::Core'   => facts( subs => 40 ),
            'Example::Run'    => facts( subs => 7 ),
            'Example::Select' => facts( subs => 5 ),
        );
        return Architecture::violations( { layer => \%layer }, \%library );
    };
    is $judged->(12), [], 'a layer at its ceiling passes, and a layer without a ceiling holds any number of subs';
    is $judged->(11), ['shell holds 12 subs, over the ceiling of 11 in the map'], 'a sub over the ceiling fails';
    is $judged->(13), ['shell holds 12 subs, and the map still allows 13'],
      'a ceiling that the layer left behind fails';
};

sub text_of ($file) {
    open my $handle, '<:raw', $file or die "read $file: $!";
    my $text = do { local $/ = undef; readline $handle };
    close $handle or die "close $file: $!";
    return $text;
}

my $map     = TOML::Tiny::from_toml( text_of('xt/architecture.toml') );
my %file    = map { Library::package_of($_) => $_ } Library::modules()->@*;
my @modules = sort keys %file;
my %library = map { $_ => Architecture::facts( text_of( $file{$_} ), \@modules ) } @modules;
my %layer   = $map->{layer}->%*;

subtest 'the library keeps the layers of its map' => sub {
    Gate::findings( 'architecture', Architecture::violations( $map, \%library ) );
};
for my $name ( sort keys %layer ) {
    my @held = $layer{$name}{modules}->@*;
    my $subs = sum0 map { $library{$_}{subs} } @held;
    note sprintf 'the %s layer holds %d modules and %d subs', $name, scalar @held, $subs;
}
my $kept = Architecture::kept( $map, \%library );
Gate::checked( 'modules of the library',                    scalar @modules,                  at_least => 95 );
Gate::checked( 'modules of the core',                       scalar $layer{core}{modules}->@*, at_least => 60 );
Gate::checked( 'modules of the core that reach no finding', scalar $kept->@*,                 at_least => 27 );

done_testing;
