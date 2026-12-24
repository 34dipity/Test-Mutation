package WindowsCheck;
use v5.36;
use Digest::SHA    ();
use File::Basename qw(basename);
use File::Copy     qw(copy);
use IPC::Open3     ();

my $SWITCHES     = '-Mlib=t/lib -MNoUncapturedWarnings -MNoVanishedSharedTemporaries -MNoLostWrappers';
my $CAPABILITIES = 'windows-native,perl-threads,git,class,toolchain';
my @TESTS        = qw(
  t/unit/*.t
  t/shim/*.t
  t/assumptions/*.t
  t/contract/*.t
  t/e2e/changed-directory.t
  t/e2e/cli-errors.t
  t/e2e/journeys.t
  t/e2e/library.t
  t/e2e/memory-limit.t
  t/e2e/names-outside-ascii.t
  t/e2e/run-events.t
  t/e2e/windows-exec.t
);

sub tests () { return @TESTS }

sub received ( $archive, $expected, $directory ) {
    my $kept = "$directory/" . basename($archive);
    copy( $archive, $kept ) or die "keep $archive: $!\n";
    my $digest = Digest::SHA->new(256)->addfile( $kept, 'b' )->hexdigest;
    die "the received archive has the SHA-256 $digest\n" if $digest ne $expected;
    return $kept;
}

sub modules ( $data, $snapshot ) {
    my $digest = Digest::SHA->new(256)->addfile( $snapshot, 'b' )->hexdigest;
    return "$data/test-mutation/modules-" . substr $digest, 0, 12;
}

sub steps (%place) {
    my ( $perl, $make, $prefix, $modules ) = @place{qw(perl make prefix modules)};
    my %plain   = map { $_ => $place{temporary} } qw(TEMP TMP TMPDIR);
    my %locked  = ( %plain, PERL_CARTON_MIRROR => 'https://cpan.metacpan.org' );
    my %build   = ( %plain, PERL5LIB           => "$modules/lib/perl5" );
    my %quoted  = ( %build, map { $_ => $place{quoted} } keys %plain );
    my %checked = (
        %quoted,
        HARNESS_OPTIONS       => 'j4',
        HARNESS_PERL_SWITCHES => $SWITCHES =~ s/ (?=-MNoVanished)/ -MOwnTemporaryDirectory /r,
        TEST_MUTATION_REQUIRE => $CAPABILITIES,
    );
    my %archive = ( %plain, TEST_MUTATION_DISTRIBUTION => $place{archive} );
    return (
        [ \%locked,  $perl, qw(-S carton install --deployment --without develop --path), $modules ],
        [ \%build,   $perl, 'Makefile.PL',                                               "INSTALL_BASE=$prefix" ],
        [ \%build,   $make, 'install' ],
        [ \%checked, $make, 'test',                          "TEST_FILES=@TESTS" ],
        [ \%quoted,  $perl, 'xt/bin/check-installed-driver', $prefix ],
        [ \%archive, $perl, qw(-S prove -lv xt/install) ],
    );
}

sub stages (%place) {
    my ( $modules, $makefile, $install, @checks ) = steps(%place);
    return ( [$modules], [$makefile], [$install], \@checks );
}

sub run_together (@steps) {
    my ( @started, @failed );
    for my $step (@steps) {
        my ( $environment, @command ) = @$step;
        local @ENV{ keys %$environment } = values %$environment;
        my $pid = IPC::Open3::open3( my $input, '>&STDOUT', '>&STDERR', @command );
        close $input or die "close the input of @command: $!\n";
        push @started, [ $pid, "@command" ];
    }
    for my $started (@started) {
        my ( $pid, $command ) = @$started;
        waitpid $pid, 0;
        push @failed, 'exit status ' . ( $? >> 8 ) . " from $command\n" if $?;
    }
    die @failed if @failed;
    return;
}

1;
