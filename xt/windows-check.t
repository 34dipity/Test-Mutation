use v5.36;
use Test2::V0;
use lib 't/lib', 'xt/lib';
use WindowsCheck ();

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

done_testing;
