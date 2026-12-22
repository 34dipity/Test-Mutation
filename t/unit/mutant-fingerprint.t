use v5.36;
use Test2::V0;
use Test::Mutation::Mutant;

sub addition_in ( $source, %fields ) {
    my $start = index $source, q{+};
    my @lines = split /\n/, substr( $source, 0, $start ), -1;
    my $place = [ scalar @lines, 1 + length $lines[-1] ];
    return Test::Mutation::Mutant->new(
        id          => 'abcdefabcdef',
        path        => 'lib/Inc.pm',
        mutator     => 'arithmetic',
        start       => $start,
        end         => $start + 1,
        original    => q{+},
        replacement => q{-},
        description => 'replaced + with -',
        from        => $place,
        to          => [ $place->[0], $place->[1] + 1 ],
        scope       => [ $place->[0], $place->[0] ],
        %fields,
    );
}

subtest 'a known site keeps the fingerprint that saved verdicts and reports hold' => sub {
    my $loaded = eval { require Test::Mutation::Mutant::Fingerprint };
    ok $loaded, 'the library computes the fingerprint in one place' or return;
    my $source = "package Inc;\n\n    sub inc { return \$_[0] + 1 }\n1;\n";
    is Test::Mutation::Mutant::Fingerprint::of_site( addition_in($source), $source ),
      'd0500040b300b5a1738b27db19d9e906322cbd766fd812041c9811148a388686', 'the digest of the site';
};

done_testing;
