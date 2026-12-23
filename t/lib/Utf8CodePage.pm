package Utf8CodePage;
use strict;
use warnings;

if ( $^O ne 'MSWin32' ) {
    no warnings 'once';
    $INC{'Win32.pm'} = __FILE__;               ## no critic (Variables::RequireLocalizedPunctuationVars)
    *Win32::GetACP = sub { return 65001 };
}

1;

__END__

=head1 NAME

Utf8CodePage - read the names of real files as UTF-8 while a test imitates Windows on another system

=cut
