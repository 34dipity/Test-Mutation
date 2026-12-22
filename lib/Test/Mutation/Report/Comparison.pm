package Test::Mutation::Report::Comparison;
use v5.36;
use Types::Standard qw(ArrayRef Dict Enum InstanceOf Maybe);
use Type::Params    qw(signature_for);
use Test::Mutation::Mutant::Fingerprint;
use Test::Mutation::Status;
use Test::Mutation::Types qw(Entry);

our $VERSION = '0.001';

my $RESULT = InstanceOf ['Test::Mutation::Result'];
my $CHANGE = Dict [ change => Enum [qw(new remaining removed)], before => Maybe [Entry], after => Maybe [Entry] ];

signature_for changes => ( named => [ before => $RESULT, after => $RESULT ], returns => ArrayRef [$CHANGE] );

sub changes ($arg) {
    my @changes;
    for my $pair ( _pairs( _sites( $arg->before ), _sites( $arg->after ) ) ) {
        my $change = _change( $pair->@{qw(before after)} );
        push @changes, { change => $change, $pair->%* } if defined $change;
    }
    return \@changes;
}

sub _sites ($result) {
    my @sites;
    for my $entry ( $result->entries->@* ) {
        my $mutant = $entry->{mutant};
        my $site   = Test::Mutation::Mutant::Fingerprint::of_site( $mutant, $result->sources->{ $mutant->path } );
        push @sites, { entry => $entry, site => $site, place => $mutant->id . " $site" };
    }
    return \@sites;
}

sub _pairs ( $earlier, $later ) {
    for my $key (qw(place site)) {
        my %waiting;
        push $waiting{ $_->{$key} }->@*, $_ for grep { !$_->{paired} } $earlier->@*;
        for my $side ( grep { !$_->{partner} } $later->@* ) {
            my $partner = shift @{ $waiting{ $side->{$key} } || [] } or next;
            $partner->{paired} = 1;
            $side->{partner}   = $partner->{entry};
        }
    }
    my @gone = grep { !$_->{paired} } $earlier->@*;
    return ( map { { before => $_->{partner}, after => $_->{entry} } } $later->@* ),
      ( map { { before => $_->{entry}, after => undef } } @gone );
}

sub _change ( $before, $after ) {
    my ( $was, $is ) = map { $_ && Test::Mutation::Status::of( $_->{status} )->role eq 'undetected' } $before, $after;
    return $was ? 'remaining' : 'new' if $is;
    return $was ? 'removed'   : undef;
}

1;

__END__

=head1 NAME

Test::Mutation::Report::Comparison - name the changes that differ between two reports

=head1 FUNCTIONS

=head2 changes

Returns the C<change>, the entry C<before>, and the entry C<after> of each mutant that either report leaves undetected.
The mutants of the later report come first, each side in the order of its report.

=cut
