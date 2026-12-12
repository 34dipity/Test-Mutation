use v5.36;
use Test2::V0;
use B::Deparse ();

# The return-value mutator leaves a return of empty lists alone, because the interpreter returns what a bare return returns.
# B::Deparse still prints the two returns apart, so the same-code check can't settle such a mutant after the tests.

my $bare  = sub { return };
my @forms = (
    [ 'a return of an empty list',       sub { return () } ],
    [ 'a return of a nested empty list', sub { return ( () ) } ],
    [ 'a return of two empty lists',     sub { return ( (), () ) } ],
);
my $deparse = B::Deparse->new;

# A statement follows the call, so the call runs in void context and not in the context of the block.
my $void = sub ($code) {
    my $finished;
    my $warned = warnings { $code->(); $finished = 1 };
    return [ $finished, $warned ];
};
my $context;
$void->( sub { $context = defined wantarray ? 'a value' : 'void'; return } );
is $context, 'void', 'the void comparison calls each form in void context';

for my $form (@forms) {
    my ( $name, $code ) = @$form;
    is [ $code->() ],       [ $bare->() ],       "$name gives the list of a bare return";
    is scalar( $code->() ), scalar( $bare->() ), "$name gives the scalar of a bare return";
    is $void->($code),      $void->($bare),      "$name finishes in void context as a bare return does";
    isnt $deparse->coderef2text($code), $deparse->coderef2text($bare),
      "B::Deparse prints $name apart from a bare return";
}

done_testing;
