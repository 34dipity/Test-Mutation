package Test::Mutation::Report::Sarif;
use v5.36;
use Cpanel::JSON::XS ();
use Types::Standard  qw(InstanceOf Str);
use Type::Params     qw(signature_for);
use Test::Mutation::Mutant::Fingerprint;
use Test::Mutation::Mutator::Catalog;
use Test::Mutation::Status;

our $VERSION = '0.001';

my $SCHEMA = 'https://docs.oasis-open.org/sarif/sarif/v2.1.0/errata01/os/schemas/sarif-schema-2.1.0.json';
my $ROOT   = 'PROJECTROOT';
my %LEVEL  = ( warning => 'warning', notice => 'note' );
my $HELP   = join q{ }, 'Run mutation show with the identifier in the message to see the change.',
  'Add a test that fails with the change.',
  'If the change keeps the behavior, suppress it with a ## no mutate comment and its reason.';

signature_for render => ( positional => [ InstanceOf ['Test::Mutation::Result'] ], returns => Str );

sub render ($result) {
    my @entries = grep { defined Test::Mutation::Status::of( $_->{status} )->annotation } $result->entries->@*;
    my %used    = map  { $_->{mutant}->mutator => 1 } @entries;
    my @names   = sort keys %used;
    my %index   = map { $names[$_] => $_ } 0 .. $#names;
    my $run     = {
        tool => { driver => { name => 'Test::Mutation', version => $VERSION, rules => [ map { _rule($_) } @names ] } },
        columnKind         => 'unicodeCodePoints',
        originalUriBaseIds => { $ROOT => { description => { text => 'The root directory of the project.' } } },
        results            => [ map { _result( $_, \%index, $result->sources->{ $_->{mutant}->path } ) } @entries ],
    };
    my $log = { '$schema' => $SCHEMA, version => '2.1.0', runs => [$run] };
    return Cpanel::JSON::XS->new->canonical->pretty->encode($log);
}

sub _rule ($name) {
    my ($mutator) = grep { $_->name eq $name } Test::Mutation::Mutator::Catalog::mutators()->@*;
    my $text = ( $mutator ? $mutator->description : 'Applies a mutator that this version does not describe' ) . q{.};
    return {
        id               => $name,
        shortDescription => { text => $text },
        fullDescription  => { text => "$text A result is a change that no test detected." },
        help             => { text => $HELP },
    };
}

sub _result ( $entry, $index, $text ) {
    my ( $mutant, $status ) = ( $entry->{mutant}, Test::Mutation::Status::of( $entry->{status} ) );
    my ( $from, $to ) = ( $mutant->from, $mutant->to );
    my $place = {
        artifactLocation => { uri => _reference( $mutant->path ), uriBaseId => $ROOT },
        region => { startLine => $from->[0], startColumn => $from->[1], endLine => $to->[0], endColumn => $to->[1] },
    };
    return {
        ruleId              => $mutant->mutator,
        ruleIndex           => $index->{ $mutant->mutator },
        level               => $LEVEL{ $status->annotation },
        message             => _message( $status->heading . ': ' . $mutant->description . ' (' . $mutant->id . ').' ),
        locations           => [ { physicalLocation => $place } ],
        partialFingerprints =>
          { 'testMutationSite/v1' => Test::Mutation::Mutant::Fingerprint::of_site( $mutant, $text ) },
    };
}

sub _reference ($path) {
    my $bytes = $path;
    utf8::encode($bytes) if !utf8::downgrade( $bytes, 1 );
    return $bytes =~ s{([^A-Za-z0-9._~/-])}{sprintf '%%%02X', ord $1}ger;
}

sub _message ($text) {
    return { text => $text =~ s/([{}])/$1$1/gr };
}

1;

__END__

=head1 NAME

Test::Mutation::Report::Sarif - render a result in the Static Analysis Results Interchange Format

=head1 FUNCTIONS

=head2 render

Returns a log of SARIF 2.1.0 with one result for each undetected change and each timeout.
The rule of a result is the mutator that proposed the change.
Each path is relative to C<PROJECTROOT>, the root directory of the project, and the log leaves out the place of that directory.

=cut
