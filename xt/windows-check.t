use v5.36;
use Test2::V0;
use lib 't/lib', 'xt/lib';
use Gate;
use Library                ();
use Test::Mutation::Source ();
use WindowsCheck           ();

subtest 'the native check tests the installed driver and installs the archive' => sub {
    my @steps = WindowsCheck::steps( map { $_ => "<$_>" } qw(archive make modules perl prefix quoted temporary) );
    my @tests = WindowsCheck::tests();
    is [ map { join q{ }, $_->@[ 1 .. $#$_ ] } @steps ],
      [
        '<perl> -S carton install --deployment --without develop',
        '<perl> Makefile.PL INSTALL_BASE=<prefix>',
        '<make> install',
        "<make> test TEST_FILES=@tests",
        '<perl> xt/bin/check-installed-driver <prefix>',
        '<perl> -S prove -lv xt/install',
      ],
      'the order of the commands';
    for my $name (qw(TEMP TMP TMPDIR)) {
        is [ map { $_->[0]{$name} } @steps ], [ ('<temporary>') x 3, ('<quoted>') x 2, '<temporary>' ],
          "the tests take a quoted temporary directory from $name";
    }
    is [ map { $_->[0]{PERL5LIB} } @steps ], [ undef, ('<modules>') x 4, undef ],
      'the archive finds no locked dependency of the checkout';
    is $steps[-1][0]{TEST_MUTATION_DISTRIBUTION}, '<archive>', 'the last command installs the received archive';
};

subtest 'every native test belongs to the Windows check' => sub {
    my @tests = Library::tests('t')->@*;
    my @native =
      grep { Test::Mutation::Source::read_bytes($_) =~ /Capability::(?:need|has)\(\s*'windows-native'/ } @tests;
    my %listed;
    for my $name ( WindowsCheck::tests() ) {
        my $pattern = quotemeta($name) =~ s{\\[*]}{[^/]*}gr;
        my @matched = grep { /\A$pattern\z/ } @tests;
        ok scalar @matched, "$name names an existing test";
        $listed{$_} = 1 for @matched;
    }
    is [ grep { !$listed{$_} } @native ], [], 'a test for Windows alone runs there';
    Gate::checked( 'native Windows tests',       scalar @native,      at_least => 6 );
    Gate::checked( 'tests of the Windows check', scalar keys %listed, at_least => 60 );
};

done_testing;
