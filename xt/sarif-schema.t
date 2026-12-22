use v5.36;
use Test2::V0;
use Digest::SHA        ();
use JSON::PP           ();
use JSON::Schema::Tiny ();
use lib 't/contract/lib', 't/e2e/lib', 't/lib';
use Gate;
use Samples;
use Space;
use Test::Mutation::Report::Comparison;
use Test::Mutation::Report::Sarif;

my $path = 'xt/schema/sarif-schema-2.1.0.json';
is Digest::SHA->new(256)->addfile($path)->hexdigest, 'c3b4bb2d6093897483348925aaa73af03b3e3f4bd4ca38cef26dcb4212a2682e',
  'the schema is the pinned file of the standard';

open my $handle, '<:raw', $path or die "read $path: $!";
my $schema = JSON::PP->new->decode( do { local $/ = undef; readline $handle } );
is delete $schema->{'$schema'}, 'http://json-schema.org/draft-04/schema#', 'the schema follows draft 4';
my $identifier = delete $schema->{id};

sub keywords ($part) {
    return if ref $part ne 'HASH';
    my @inner = ( $part->@{qw(items additionalProperties)}, map { @{ $part->{$_} || [] } } qw(anyOf oneOf) );
    push @inner, map { values %{ $part->{$_} || {} } } qw(properties definitions);
    return ( keys $part->%*, map { keywords($_) } @inner );
}

my @shared = (
    qw($ref additionalProperties anyOf default definitions description enum format items maximum minItems minimum),
    qw(oneOf pattern properties required title type uniqueItems)
);
my %different = map { $_ => 1 } keywords($schema);
delete @different{@shared};
is [ keys %different ], [], 'draft 7 gives every keyword of the schema the same meaning';

my $draft7 = JSON::Schema::Tiny->new( specification_version => 'draft7' );

sub errors ($log) {
    return [ map { "$_->{instanceLocation}: $_->{error}" } @{ $draft7->evaluate( $log, $schema )->{errors} || [] } ];
}

sub log_of (@arguments) {
    return JSON::PP->new->decode( Test::Mutation::Report::Sarif::render(@arguments) );
}

is log_of( Samples::result() )->{'$schema'}, $identifier, 'a log names the schema by its identifier';

subtest 'every report and every comparison of the contract space follows the schema' => sub {
    my ( @broken, %count );
    for my $shape ( Space::shapes()->@* ) {
        my $before;
        for my $case ( map { ( [ $_->@*, undef ], [ $_->@*, 'INT' ] ) } Space::result_sets()->@* ) {
            my ( $label, $names, $signal ) = $case->@*;
            my $after = Samples::result( statuses => $names, interrupted => $signal, $shape->%{qw(letters lines)} );
            my @logs  = ( log_of($after) );
            push @logs, log_of( $after, Test::Mutation::Report::Comparison::changes( before => $_, after => $after ) )
              for grep { defined } $before;
            for my $log (@logs) {
                my ($error) = errors($log)->@*;
                push @broken, "$shape->{label} $label: $error" if defined $error;
                $count{ $_->{baselineState} || 'reported' }++ for $log->{runs}[0]{results}->@*;
            }
            $before = $after;
        }
    }
    is \@broken, [], 'every log follows the schema';
    Gate::checked( "results that are $_", $count{$_}, at_least => 12 ) for qw(reported new unchanged absent);
};

subtest 'the gate rejects a log that breaks the schema' => sub {
    my $region = sub ($run) { return $run->{results}[0]{locations}[0]{physicalLocation}{region} };
    my %broken = (
        'a line before the first'  => sub ($run) { $region->($run)->{startLine}      = 0 },
        'a line as a text'         => sub ($run) { $region->($run)->{startLine}      = '1' },
        'an unknown level'         => sub ($run) { $run->{results}[0]{level}         = 'notice' },
        'an unknown state'         => sub ($run) { $run->{results}[0]{baselineState} = 'gone' },
        'a result without message' => sub ($run) { delete $run->{results}[0]{message} },
        'a tool without a name'    => sub ($run) { delete $run->{tool}{driver}{name} },
        'an unknown property'      => sub ($run) { $run->{mutants} = [] },
        'a success without a word' => sub ($run) { delete $run->{invocations}[0]{executionSuccessful} },
    );
    for my $name ( sort keys %broken ) {
        my $log = log_of( Samples::result( statuses => ['Survived'] ) );
        $broken{$name}->( $log->{runs}[0] );
        ok scalar( errors($log)->@* ), $name;
    }
};

done_testing;
