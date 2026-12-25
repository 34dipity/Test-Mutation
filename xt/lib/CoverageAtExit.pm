package CoverageAtExit;
use v5.36;

my $switches = $ENV{HARNESS_PERL_SWITCHES};
if ( defined $switches && $switches =~ /-MCoverageAtExit\b/ ) {
    ( my $library = $INC{'CoverageAtExit.pm'} ) =~ s{/CoverageAtExit[.]pm\z}{};
    ( my $others  = $switches )                 =~ s{(?:\A|\s)-Mlib=\Q$library\E(?=\s|\z)}{ }g;
    my @kept = grep { !/\A-MCoverageAtExit(?:=|\z)/ } split q{ }, $others;
    if (@kept) { $ENV{HARNESS_PERL_SWITCHES} = join q{ }, @kept }    ## no critic (Variables::RequireLocalizedPunctuationVars)
    else       { delete $ENV{HARNESS_PERL_SWITCHES} }
}

sub import ( $class, @tests ) {
    die "load Devel::Cover before CoverageAtExit\n" unless defined &Devel::Cover::report;
    return if grep { $0 =~ m{(?:\A|/)\Q$_\E\z} } @tests;
    my $origin = $$;
    my $report = \&Devel::Cover::report;
    no warnings 'redefine';
    *Devel::Cover::report = sub (@arguments) {
        return if $$ != $origin && ${^GLOBAL_PHASE} eq 'RUN';
        return $report->(@arguments);
    };
    return;
}

1;

__END__

=head1 NAME

CoverageAtExit - keep the coverage of a forked child until it exits

=head1 SYNOPSIS

  perl -MDevel::Cover -Mlib=xt/lib -MCoverageAtExit=t/unit/pool-capture.t t/unit/pool.t

=head1 DESCRIPTION

Devel::Cover writes a coverage run just before each C<exec>, and the run holds all that the process has covered.
A command that a test starts under a time limit would spend that limit on the run.
A forked child skips the run in every test except the named ones.
The child still writes a run when it exits, and the test process itself keeps every run.

A supervisor leaves through C<POSIX::_exit> and writes no run of its own.
The lines that a child runs before its C<exec> reach the database through the named tests alone.
Name a test whose commands have a limit far beyond the few seconds that a run takes.

The module removes itself and its library from C<HARNESS_PERL_SWITCHES>.
A process that the test starts, such as a nested prove in a fixture project, keeps Devel::Cover without this module.
