package CoverageAtExit;
use v5.36;

sub import ( $class, @directories ) {
    die "load Devel::Cover before CoverageAtExit\n" unless defined &Devel::Cover::report;
    return                                          unless grep { $0 =~ m{(?:\A|/)\Q$_\E/} } @directories;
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

  perl -MDevel::Cover -Mlib=xt/lib -MCoverageAtExit=t/e2e t/e2e/runner.t

=head1 DESCRIPTION

Devel::Cover writes a coverage run just before each C<exec>, and the run holds all that the process has covered.
A forked child of a test under one of the named directories skips that run.
The child still writes a run when it exits, and the test process itself keeps every run.
