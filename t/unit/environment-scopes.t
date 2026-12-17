use v5.36;
use Test2::V0;
use Test::Mutation::Environment;

# A child started after the scope reports whether the process environment holds the name, and with which value.
sub inherited ($name) {
    open my $child, '-|', $^X, '-e', "print exists \$ENV{$name} ? qq{[\$ENV{$name}]} : q{missing}"
      or die "start Perl: $!";
    my $seen = do { local $/ = undef; <$child> };
    close $child or die "close Perl: $!";
    return $seen;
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
        sub { return [ exists $ENV{$kept} ? 'kept' : 'removed', inherited($kept), inherited($added) ] } );
    is $inside,     [ 'removed', 'missing', '[inside]' ], 'a child of the code sees the changed names';
    is $ENV{$kept}, 'before',                             'a removed name gets its value back';
    ok !exists $ENV{$added}, 'a set name that was missing is missing again';
    is [ inherited($kept), inherited($added) ], [ '[before]', 'missing' ], 'a later child sees the earlier names';
};

subtest 'an undefined entry stays out of the process environment after the scope' => sub {
    for my $change ( undef, 'inside' ) {
        my $form = defined $change ? 'sets' : 'removes';
        undefined_entry($undefined);
        is inherited($undefined), 'missing', "before a scope that $form the name, a child finds no variable";
        Test::Mutation::Environment::scoped( { $undefined => $change }, sub { return 1 } );
        is inherited($undefined), 'missing', "after a scope that $form the name, a child finds no variable";
        ok !exists $ENV{$undefined}, "after a scope that $form the name, %ENV holds no entry for it";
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
