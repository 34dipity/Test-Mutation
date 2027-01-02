package Workers;
use v5.36;
use IO::Handle ();
use JSON::PP   ();
use List::Util ();
use POSIX      ();

sub _share_of ( $worker, $jobs, $items, $code ) {
    return [ map { [ $_, $code->( $items->[$_], $worker ) ] } grep { $_ % $jobs == $worker } 0 .. $items->$#* ];
}

sub _pass_on ($message) {
    print JSON::PP->new->utf8->encode($message);
    STDOUT->flush;
    return;
}

sub _received ($reader) {
    my $text = do { local $/ = undef; readline $reader };
    close $reader;
    my $message = length $text ? JSON::PP->new->utf8->decode($text) : {};
    die $message->{error} || "a worker ended without its results\n" if !$message->{results};
    return $message->{results}->@*;
}

sub results ( $items, $jobs, $code ) {
    my ( @readers, @results );
    for my $worker ( 0 .. List::Util::min( $jobs, scalar $items->@* ) - 1 ) {
        my $pid = open my $reader, q{-|};
        die "cannot fork: $!\n" if !defined $pid;
        if ( !$pid ) {
            my $share = eval { _share_of( $worker, $jobs, $items, $code ) };
            _pass_on( $share ? { results => $share } : { error => "$@" } );
            POSIX::_exit(0);
        }
        push @readers, $reader;
    }
    $results[ $_->[0] ] = $_->[1] for map { _received($_) } @readers;
    return \@results;
}

1;
