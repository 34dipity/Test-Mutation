use v5.36;
use Test2::V0;
use Test::Mutation::Types qw(Rejected);

subtest 'each rule that refuses a change has a reason' => sub {
    my $loaded = eval { require Test::Mutation::Mutant::Refusal };
    ok $loaded, 'the module exists' or return;
    my $rules = Test::Mutation::Mutant::Refusal::rules();
    is [ map { [ $_, Test::Mutation::Mutant::Refusal::reason($_) ] } @$rules ],
      [
        [ 'unresolved-call', 'the file resolves no function of the other name' ],
        [ 'same-text',       'the replacement equals the original text' ],
        [ 'line-count',      'the replacement has another number of lines' ],
        [ 'here-document',   'the change cuts a here-document' ],
        [ 'declaration',     'the change removes a declaration that later code names' ],
        [ 'final-value',     'the statement is a value alone, such as the true value that ends a module' ],
        [ 'same-result',     'another change leaves the same text' ],
        [ 'same-code',       'another change compiles to the same code' ],
      ],
      'the rules stand in the order in which the generator asks them';
    is [ grep { !Rejected->check( { mutator => 'negation', line => 1, rule => $_ } ) } @$rules ], [],
      'the generator can refuse a change under every rule';
    ok !Rejected->check( { mutator => 'negation', line => 1, rule => 'absent' } ), 'and under no other rule';
    isa_ok dies { Test::Mutation::Mutant::Refusal::reason('absent') }, ['Error::TypeTiny'], 'a rule without a reason';
};

done_testing;
