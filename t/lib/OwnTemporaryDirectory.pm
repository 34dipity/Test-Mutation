package OwnTemporaryDirectory;
use strict;
use warnings;
use File::Temp ();

$ENV{HARNESS_PERL_SWITCHES} =~ s/-MOwnTemporaryDirectory\b//;
@ENV{qw(TEMP TMP TMPDIR)} = ( File::Temp::tempdir( CLEANUP => 1 ) ) x 3;    ## no critic (Variables::RequireLocalizedPunctuationVars)

1;

__END__

=head1 NAME

OwnTemporaryDirectory - give each test process its own temporary directory

=head1 SYNOPSIS

  HARNESS_PERL_SWITCHES='-Mlib=t/lib -MOwnTemporaryDirectory' prove -lj4 t/unit

=head1 DESCRIPTION

Test2 seeds C<srand> with the local date, so test processes that run at the same time draw the same L<File::Temp> names.
On Windows, a name that another process holds or removes stops C<File::Temp> with C<Permission denied>.
The module creates a directory before the test draws its first name, and the directory disappears with the test process.

Load the module after C<NoUncapturedWarnings>, so a directory that can't disappear fails its test.
Load it before a module that reads the temporary directory, such as C<NoVanishedSharedTemporaries>.
The module takes itself out of C<HARNESS_PERL_SWITCHES>, so a harness that the test starts keeps the directory of the test.

=cut
