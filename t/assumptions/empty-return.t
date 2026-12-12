use v5.36;
use Test2::V0;
use B::Deparse ();

# The return-value mutator leaves a return of empty lists alone, because the interpreter returns what a bare return returns.
# B::Deparse still prints the two returns apart, so the same-code check can't settle such a mutant after the tests.

my $bare  = sub { return };
my @forms = (
    [ 'an empty list',       sub { return () } ],
    [ 'a nested empty list', sub { return ( () ) } ],
    [ 'two empty lists',     sub { return ( (), () ) } ],
);
my $deparse = B::Deparse->new;
for my $form (@forms) {
    my ( $name, $code ) = @$form;
    is [ $code->() ],       [ $bare->() ],       "$name gives the list of a bare return";
    is scalar( $code->() ), scalar( $bare->() ), "$name gives the scalar of a bare return";
    isnt $deparse->coderef2text($code), $deparse->coderef2text($bare),
      "B::Deparse prints $name apart from a bare return";
}

done_testing;
