package Test::Mutation::Report::Sarif;
use v5.36;
use Cpanel::JSON::XS ();
use Types::Standard  qw(InstanceOf Str);
use Type::Params     qw(signature_for);
use Test::Mutation::Mutant::Fingerprint;
use Test::Mutation::Status;

our $VERSION = '0.001';

my %LEVEL = ( warning => 'warning', notice => 'note' );

signature_for render => ( positional => [ InstanceOf ['Test::Mutation::Result'] ], returns => Str );

sub render ($result) {
    my @entries = grep { defined Test::Mutation::Status::of( $_->{status} )->annotation } $result->entries->@*;
    my %used    = map  { $_->{mutant}->mutator => 1 } @entries;
    my @names   = sort keys %used;
    my %index   = map { $names[$_] => $_ } 0 .. $#names;
    my @rules   = map { { id => $_ } } @names;
    my $run     = {
        tool       => { driver => { name => 'Test::Mutation', version => $VERSION, rules => \@rules } },
        columnKind => 'unicodeCodePoints',
        results    => [ map { _result( $_, \%index, $result->sources->{ $_->{mutant}->path } ) } @entries ],
    };
    return Cpanel::JSON::XS->new->canonical->pretty->encode( { version => '2.1.0', runs => [$run] } );
}

sub _result ( $entry, $index, $text ) {
    my ( $mutant, $status ) = ( $entry->{mutant}, Test::Mutation::Status::of( $entry->{status} ) );
    my ( $from, $to ) = ( $mutant->from, $mutant->to );
    my $place = {
        artifactLocation => { uri => $mutant->path, uriBaseId => 'PROJECTROOT' },
        region => { startLine => $from->[0], startColumn => $from->[1], endLine => $to->[0], endColumn => $to->[1] },
    };
    return {
        ruleId              => $mutant->mutator,
        ruleIndex           => $index->{ $mutant->mutator },
        level               => $LEVEL{ $status->annotation },
        message             => { text => $status->heading . ': ' . $mutant->description . ' (' . $mutant->id . ').' },
        locations           => [ { physicalLocation => $place } ],
        partialFingerprints =>
          { 'testMutationSite/v1' => Test::Mutation::Mutant::Fingerprint::of_site( $mutant, $text ) },
    };
}

1;

__END__

=head1 NAME

Test::Mutation::Report::Sarif - render a result in the Static Analysis Results Interchange Format

=head1 FUNCTIONS

=head2 render

Returns a log of SARIF 2.1.0 with one result for each undetected change and each timeout.

=cut
