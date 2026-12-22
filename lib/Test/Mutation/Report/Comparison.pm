package Test::Mutation::Report::Comparison;
use v5.36;
use Types::Standard qw(ArrayRef Bool Dict Enum InstanceOf Maybe);
use Type::Params    qw(signature_for);
use Test::Mutation::Mutant::Fingerprint;
use Test::Mutation::Status;
use Test::Mutation::Types qw(Entry);

our $VERSION = '0.001';

my $RESULT = InstanceOf ['Test::Mutation::Result'];
my $CHANGE = Dict [
    change => Enum [qw(new remaining detected suppressed removed undecided unmeasured)],
    before => Maybe [Entry],
    after  => Maybe [Entry],
];

signature_for changes => ( named => [ before => $RESULT, after => $RESULT ], returns => ArrayRef [$CHANGE] );

sub changes ($arg) {
    my $after    = $arg->after;
    my $complete = covers_project($after);
    my %unread   = map { $_->{path} => 1 } $after->problems->@*;
    my @changes;
    for my $pair ( _pairs( _sites( $arg->before ), _sites($after) ) ) {
        my ( $was, $is ) = map { $_ && Test::Mutation::Status::of( $_->{status} ) } $pair->@{qw(before after)};
        my $change = _change( $was, $is ) or next;
        $change = 'unmeasured' if !$is && ( !$complete || $unread{ $pair->{before}{mutant}->path } );
        push @changes, { change => $change, $pair->%* };
    }
    return \@changes;
}

signature_for covers_project => ( positional => [$RESULT], returns => Bool );

sub covers_project ($result) {
    return !( keys $result->selection->%*
        || defined $result->shard
        || defined $result->interrupted
        || $result->baseline_failures->@* );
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

sub _change ( $was, $is ) {
    my $role = $was ? $was->role : 'outside';
    return $role eq 'undetected' ? 'remaining' : 'new' if $is && $is->role eq 'undetected';
    my $outcome = _outcome($is);
    return $outcome if $was && defined $was->annotation;
    return          if $outcome ne 'undecided';
    return $is->name eq 'CompileError' && $role ne 'detected' ? undef : $outcome;
}

sub _outcome ($is) {
    return 'removed'    if !$is;
    return 'detected'   if $is->role eq 'detected';
    return 'suppressed' if $is->name eq 'Ignored';
    return 'unmeasured' if $is->name eq 'Pending';
    return 'undecided';
}

1;

__END__

=head1 NAME

Test::Mutation::Report::Comparison - name the changes that differ between two reports

=head1 DESCRIPTION

The mutants of two reports pair by the fingerprint of L<Test::Mutation::Mutant::Fingerprint>.
An edit on another line therefore keeps the pair.
Among mutants on equal lines, the one with the same identifier comes first, and the others pair in the order of the reports.

=head1 FUNCTIONS

=head2 changes

Returns the C<change>, the entry C<before>, and the entry C<after> of each mutant that the comparison names.
The mutants of the later report come first, each side in the order of its report.

The change is C<new> or C<remaining> for a mutant that the later report leaves undetected.
It is C<undecided> for a mutant without a verdict in the later report.
The other words name what became of a mutant that the earlier report left undetected or stopped at a limit.
They are C<detected>, C<suppressed>, C<removed>, and C<unmeasured>.
A mutant without a partner counts as C<removed> only when the later report covers its file completely.

=head2 covers_project

True when the report of a run covers the whole project.
The run then selected no part of the mutants, ended on its own, and passed its original tests.

=cut
