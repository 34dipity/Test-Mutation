package WindowsCheck;
use v5.36;
use Digest::SHA    ();
use File::Basename qw(basename);
use File::Copy     qw(copy);

my $SWITCHES     = '-Mlib=t/lib -MNoUncapturedWarnings -MNoVanishedSharedTemporaries -MNoLostWrappers';
my $CAPABILITIES = 'windows-native,perl-threads,git,class,toolchain';
my @TESTS        = qw(
  t/unit/windows-job-stop.t
  t/unit/bounded-windows-process-capture.t
  t/unit/bounded-windows-process-policy.t
  t/unit/bounded-command-capture.t
  t/unit/windows-events.t
  t/unit/build.t
  t/contract/*.t
  t/unit/native-path.t
  t/unit/command-outcome.t
  t/unit/runner-transitions.t
  t/unit/publication-lock.t
  t/unit/publication-capability.t
  t/unit/publication-transaction.t
  t/unit/publication-diagnostics.t
  t/unit/publication-lock-outcomes.t
  t/unit/previous-report-lock.t
  t/unit/merge-report-lock.t
  t/unit/windows-publication.t
  t/unit/compiler-input-roots.t
  t/unit/windows-driver-exit.t
  t/unit/windows-pool.t
  t/unit/windows-workspace-permissions.t
  t/unit/project.t
  t/unit/runner-work.t
  t/unit/signals.t
  t/shim/compiler-absolute-paths.t
  t/shim/compiler-inputs.t
  t/shim/harness.t
  t/shim/load-state.t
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
        HARNESS_PERL_SWITCHES => "-Mlib=t/lib -MOwnTemporaryDirectory $SWITCHES",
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

1;
