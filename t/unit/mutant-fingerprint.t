use v5.36;
use Test2::V0;
use File::Temp ();
use lib 't/e2e/lib';
use Fixture qw(write_file);
use Test::Mutation::Mutant;
use Test::Mutation::Runner;
use Test::Mutation::Settings;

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

subtest 'a site keeps its fingerprint while the edits stay on other lines' => sub {
    is( Test::Mutation::Runner->can('_site_fingerprint'), undef, 'the runner computes no fingerprint of its own' );
    my $project      = File::Temp::tempdir( CLEANUP => 1 );
    my $config       = Test::Mutation::Settings::of_call( { root => $project } );
    my $fingerprints = sub ($text) {
        write_file( "$project/lib/Last.pm", $text );
        my $mutants = Test::Mutation::Runner::analyze($config)->{mutants};
        return [ map { Test::Mutation::Mutant::Fingerprint::of_site( $_, $text ) } $mutants->@* ];
    };
    my $line   = 'sub inc { return $_[0] + 1 } 1;';
    my $before = $fingerprints->("package Last;\n$line");
    ok $before->@* >= 2, 'the last line holds several sites';
    is $fingerprints->("package Last;\n# moved\n$line"), $before,
      'a line before the sites keeps every fingerprint, even on a last line without a newline';
    is $fingerprints->("package Last;\n$line\n# after\n"), $before, 'a line after the sites keeps every fingerprint';
    is $fingerprints->("package Last;\n\t  $line"), $before, 'an indented line keeps the fingerprints of its sites';
    my $body = "package Last;\nsub inc {\n    my \$n = shift;\n    return \$n + 1;\n}\n1;\n";
    is $fingerprints->( $body =~ s/^/    /mgr ), $fingerprints->($body),
      'an indented body keeps the fingerprint of every site that spans its lines';
    is $fingerprints->("$body# after\n"), $fingerprints->($body),
      'a line after a body keeps the fingerprint of a site that starts at the end of a line';
    isnt $fingerprints->("package Last;\n$line # changed"), $before,
      'a change on the line of a site changes its fingerprint';
};

done_testing;
