use v5.36;
use Test2::V0;
use lib 't/lib';
use Gate;
use Library;
use Test::Mutation::CompilerInputs ();
use Test::Mutation::Exit;
use Test::Mutation::Mutant::Validity;
use Test::Mutation::Mutator;

# A value of the library refuses an argument that names none of its attributes, so a misspelt name fails at once.

sub refusal ($code) {
    my $lived = eval { $code->(); 1 };
    return $lived ? 'no refusal' : "$@";
}

my %exit = ( code => 0, name => 'success', signal => undef, meaning => 'the run succeeded' );

is refusal( sub { Test::Mutation::Exit->new(%exit) } ), 'no refusal', 'the arguments of the attributes';
is refusal( sub { Test::Mutation::Exit->new( %exit, colour => 'red' ) } ),
  "the class Test::Mutation::Exit takes no argument colour\n", 'an argument that names no attribute';
is refusal( sub { Test::Mutation::Exit->new( %exit, zone => 1, colour => 'red' ) } ),
  "the class Test::Mutation::Exit takes no argument colour, zone\n", 'every such argument, in the order of the names';

my %mutator = ( name => 'arithmetic', profile => 'default', description => 'a change' );
is refusal(
    sub {
        Test::Mutation::Mutator->new( %mutator, generate => sub { [] } );
    }
  ),
  'no refusal',
  'an attribute that takes its value under another name';
is refusal(
    sub {
        Test::Mutation::Mutator->new( %mutator, generate => sub { [] }, _generate => sub { [] } );
    }
  ),
  "the class Test::Mutation::Mutator takes no argument _generate\n", 'and the name of the attribute itself';

my %validity = ( text => q{}, heredocs => [], names => { imports => [], declared => [] } );
is refusal( sub { Test::Mutation::Mutant::Validity->new(%validity) } ), 'no refusal', 'a class with a private state';
is refusal( sub { Test::Mutation::Mutant::Validity->new( %validity, _wide => \q{} ) } ),
  "the class Test::Mutation::Mutant::Validity takes no argument _wide\n", 'which no argument sets';

subtest 'the cost of a value depends on its own arguments alone' => sub {
    my $read = \&Method::Generate::Constructor::all_attribute_specs;
    no warnings 'redefine';
    local *Method::Generate::Constructor::all_attribute_specs =
      sub (@arguments) { return { $read->(@arguments)->%*, zone => 'a text that no reader takes for an attribute' } };
    is refusal( sub { Test::Mutation::Exit->new(%exit) } ), 'no refusal',
      'a construction reads no attribute that its call leaves out';
};

subtest 'each class of the library refuses an argument that it lacks' => sub {
    my @classes;
    for my $file ( grep { $_ ne 'lib/Test/Mutation/Shim.pm' } Library::modules()->@* ) {
        require $file =~ s{\Alib/}{}r;
        my $class = Library::package_of($file);
        push @classes, $class if $class ne 'Test::Mutation::Value' && $class->DOES('Test::Mutation::Value');
    }
    Gate::checked( 'classes with the role', scalar @classes, at_least => 21 );
    for my $class (@classes) {
        is refusal( sub { $class->BUILDARGS( colour => 'red' ) } ), "the class $class takes no argument colour\n",
          "$class refuses it before an object exists that a destructor would clean up";
    }
};

done_testing;
