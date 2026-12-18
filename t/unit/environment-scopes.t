use v5.36;
use Test2::V0;
use Test::Mutation::Environment;

# A child succeeds when the process environment holds the name with the value, or lacks the name for an undefined value.
sub inherits ( $name, $value ) {
    my @check =
      defined $value
      ? ( 'exit !( exists $ENV{ $ARGV[0] } && $ENV{ $ARGV[0] } eq $ARGV[1] )', $name, $value )
      : ( 'exit exists $ENV{ $ARGV[0] }', $name );
    return system( $^X, '-e', @check ) == 0;
}

# Reading through `grep` leaves an undefined entry in %ENV and the process environment without the name.
sub undefined_entry ($name) {
    my @read = grep { defined } $ENV{$name};
    return;
}

my ( $kept, $added, $undefined ) = qw(ENVIRONMENT_SCOPE_KEPT ENVIRONMENT_SCOPE_ADDED ENVIRONMENT_SCOPE_UNDEFINED);
delete @ENV{ $kept, $added, $undefined };

subtest 'a scope sets and removes names for its code' => sub {
    local $ENV{$kept} = 'before';
    my $inside = Test::Mutation::Environment::scoped( { $kept => undef, $added => 'inside' },
        sub { return [ exists $ENV{$kept}, inherits( $kept, undef ), inherits( $added, 'inside' ) ] } );
    is $inside,     [ F(), T(), T() ], 'the code and its child find the changed names';
    is $ENV{$kept}, 'before',          'a removed name gets its value back';
    ok !exists $ENV{$added}, 'a set name that was missing is missing again';
    is [ inherits( $kept, 'before' ), inherits( $added, undef ) ], [ T(), T() ],
      'a later child finds the earlier names';
};

subtest 'an undefined entry stays out of the process environment after the scope' => sub {
    for my $change ( undef, 'inside' ) {
        my $form = defined $change ? 'sets' : 'removes';
        undefined_entry($undefined);
        ok inherits( $undefined, undef ), "before a scope that $form the name, a child finds no variable";
        Test::Mutation::Environment::scoped( { $undefined => $change }, sub { return 1 } );
        ok inherits( $undefined, undef ), "after a scope that $form the name, a child finds no variable";
        ok !exists $ENV{$undefined},      "after a scope that $form the name, %ENV holds no entry for it";
    }
};

subtest 'a scope ends with the code that dies' => sub {
    local $ENV{$kept} = 'before';
    like dies {
        Test::Mutation::Environment::scoped( { $kept => 'inside', $added => 'inside' }, sub { die "stopped\n" } )
    }, qr/\Astopped$/, 'the error of the code passes through';
    is $ENV{$kept}, 'before', 'a set name gets its value back';
    ok !exists $ENV{$added}, 'a set name that was missing is missing again';
};

subtest 'a scope returns the value of its code' => sub {
    is Test::Mutation::Environment::scoped( {}, sub { return [ 1, 2 ] } ), [ 1, 2 ], 'the value comes back';
    isa_ok dies {
        Test::Mutation::Environment::scoped( { $kept => [] }, sub { return 1 } )
    }, ['Error::TypeTiny'], 'a value of a name is text or undefined';
};

done_testing;
