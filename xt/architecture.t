use v5.36;
use Test2::V0;
use lib 't/lib', 'xt/lib';
use Architecture;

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
};

done_testing;
