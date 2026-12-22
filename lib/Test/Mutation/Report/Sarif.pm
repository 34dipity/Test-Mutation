package Test::Mutation::Report::Sarif;
use v5.36;
use Cpanel::JSON::XS ();
use JSON::PP         ();
use List::Util       qw(uniqstr);
use Types::Standard  qw(ArrayRef InstanceOf Maybe Str);
use Type::Params     qw(signature_for);
use Test::Mutation::Mutant::Fingerprint;
use Test::Mutation::Mutator::Catalog;
use Test::Mutation::Outcome;
use Test::Mutation::Report::Results;
use Test::Mutation::Status;
use Test::Mutation::Types qw(Change);

our $VERSION = '0.001';

my $SCHEMA = 'https://docs.oasis-open.org/sarif/sarif/v2.1.0/errata01/os/schemas/sarif-schema-2.1.0.json';
my %LEVEL  = ( warning => 'warning', notice => 'note' );
my $HELP   = join q{ }, 'Run mutation show with the identifier in the message to see the change.',
  'Add a test that fails with the change.',
  'If the change keeps the behavior, suppress it with a ## no mutate comment and its reason.';

signature_for render => (
    positional => [
        InstanceOf ['Test::Mutation::Result'],
        Maybe [ ArrayRef [Change] ],
        { default => undef },
        Str, { default => q{} }
    ],
    returns => Str,
);

sub render ( $result, $changes, $directory ) {
    my @rows = $changes ? map { _compared($_) } $changes->@* : _reported($result);
    my ( %index, @rules );
    for my $name ( uniqstr sort map { $_->{entry}{mutant}->mutator } @rows ) {
        $index{$name} = @rules;
        push @rules, _rule($name);
    }
    my ( $base, $root ) = length $directory ? ( 'CHECKOUTROOT', 'checkout' ) : ( 'PROJECTROOT', 'project' );
    my $below  = _reference($directory);
    my $locate = sub ($path) { return { uri => $below . _reference($path), uriBaseId => $base } };
    my $run    = {
        tool               => { driver => { name => 'Test::Mutation', version => $VERSION, rules => \@rules } },
        columnKind         => 'unicodeCodePoints',
        originalUriBaseIds => { $base => { description => { text => "The root directory of the $root." } } },
        invocations        => [ _invocation( $result, $changes || [] ) ],
        results            => [ map { _result( $_, \%index, $locate ) } @rows ],
    };
    my $log = { '$schema' => $SCHEMA, version => '2.1.0', runs => [$run] };
    return Cpanel::JSON::XS->new->canonical->pretty->encode($log);
}

sub _invocation ( $result, $changes ) {
    my $failure   = Test::Mutation::Outcome::of( $result, undef )->{diagnostic};
    my @caveats   = Test::Mutation::Report::Results::caveats( $result, $changes )->@*;
    my $undecided = grep { Test::Mutation::Status::of( $_->{status} )->incomplete } $result->entries->@*;
    push @caveats, "changes without a verdict: $undecided" if $undecided;
    my @told = map { { level => 'warning', message => _message($_) } } @caveats;
    unshift @told, { level => 'error', message => _message($failure) } if defined $failure;
    return {
        executionSuccessful        => defined $failure ? JSON::PP::false : JSON::PP::true,
        toolExecutionNotifications => \@told,
    };
}

sub _reported ($result) {
    my @rows;
    for my $entry ( grep { _is_shown($_) } $result->entries->@* ) {
        my $mutant = $entry->{mutant};
        my $site   = Test::Mutation::Mutant::Fingerprint::of_site( $mutant, $result->sources->{ $mutant->path } );
        push @rows, { entry => $entry, site => $site };
    }
    return @rows;
}

sub _is_shown ($entry) {
    return $entry && defined Test::Mutation::Status::of( $entry->{status} )->annotation;
}

sub _compared ($change) {
    my ( $before, $after ) = $change->@{qw(before after)};
    if ( _is_shown($after) ) {
        my $state = !_is_shown($before) ? 'new' : $before->{status} eq $after->{status} ? 'unchanged' : 'updated';
        return { entry => $after, site => $change->{site}, state => $state };
    }
    return if !_is_shown($before) || $change->{change} eq 'unmeasured';
    return if $after && Test::Mutation::Status::of( $after->{status} )->incomplete;
    return { entry => $before, site => $change->{site}, state => 'absent' };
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

sub _result ( $row, $index, $locate ) {
    my $mutant = $row->{entry}{mutant};
    my $status = Test::Mutation::Status::of( $row->{entry}{status} );
    my ( $from, $to ) = ( $mutant->from, $mutant->to );
    my $place = {
        artifactLocation => $locate->( $mutant->path ),
        region => { startLine => $from->[0], startColumn => $from->[1], endLine => $to->[0], endColumn => $to->[1] },
    };
    return {
        ruleId              => $mutant->mutator,
        ruleIndex           => $index->{ $mutant->mutator },
        level               => $LEVEL{ $status->annotation },
        message             => _message( $status->heading . ': ' . $mutant->description . ' (' . $mutant->id . ').' ),
        locations           => [ { physicalLocation => $place } ],
        partialFingerprints => { 'testMutationSite/v1' => $row->{site} },
        ( $row->{state} ? ( baselineState => $row->{state} ) : () ),
    };
}

sub _reference ($path) {
    return _utf8_name($path) =~ s{([^A-Za-z0-9._~/-])}{sprintf '%%%02X', ord $1}ger;
}

sub _utf8_name ($path) {
    my $name = $path;
    if ( utf8::downgrade( $name, 1 ) ) {
        return $name if $^O ne 'MSWin32';
        require Test::Mutation::Windows::Path;
        $name = Test::Mutation::Windows::Path::characters($name);
    }
    utf8::encode($name);
    return $name;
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
The optional third argument is the directory of the project below the root of its checkout, with a slash at its end.
Each path then starts from C<CHECKOUTROOT>, the root directory of the checkout, as code scanning on GitHub expects.

The changes of L<Test::Mutation::Report::Comparison> give each result its state against the earlier report.
An absent result describes the earlier report, and a change that the later report leaves undecided has no result.

The notifications of the invocation name the reason that a run states no score, what limits the conclusions from the result, and the number of undecided changes.

=cut
