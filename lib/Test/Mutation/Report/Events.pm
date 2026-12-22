package Test::Mutation::Report::Events;
use v5.36;
use Cpanel::JSON::XS ();
use IO::Handle       ();
use JSON::PP         ();
use Time::HiRes      ();
use Types::Standard  qw(CodeRef Str);
use Type::Params     qw(signature_for);
use Test::Mutation::Error;
use Test::Mutation::Tree;

our $VERSION = '0.001';

my $JSON  = Cpanel::JSON::XS->new->canonical;
my %FACTS = (
    phase                      => _given('name'),
    resolved                   => _given(qw(files mutants tests)),
    copy_started               => _given(),
    copy_finished              => _given(),
    baseline_test              => \&_test,
    line_coverage_started      => _given('tests'),
    line_coverage_test         => \&_test,
    line_coverage_finished     => _given(),
    baseline_finished          => \&_baseline,
    cache_verification_started => _given('mutants'),
    mutant_finished            => \&_mutant,
    finished                   => _given(qw(total valid score counts)),
    report_written             => _given('path'),
);

sub _given (@names) {
    return sub ($data) { return $data->%{@names} };
}

sub _test ($data) {
    return ( test => $data->{test}, passed => $data->{passed} ? JSON::PP::true : JSON::PP::false );
}

sub _baseline ($data) {
    return ( failures => [ map { $_->{test} } @{ $data->{failures} || [] } ] );
}

sub _mutant ($entry) {
    my $mutant = $entry->{mutant};
    return (
        $entry->%{qw(status reason duration)},
        test    => $entry->{by},
        id      => $mutant->id,
        path    => $mutant->path,
        line    => $mutant->from->[0],
        mutator => $mutant->mutator,
    );
}

signature_for listener => ( positional => [ Str, Str ], returns => CodeRef );

sub listener ( $path, $name ) {
    my ( $file, @lines );
    return sub ( $event, $data ) {
        my $facts = $FACTS{$event} or return;
        my %line  = ( $facts->($data), event => $event, time => 0 + sprintf '%.3f', Time::HiRes::time() );
        push @lines, $JSON->encode( { map { ( $_ => $line{$_} ) } grep { defined $line{$_} } keys %line } ) . "\n";
        my $begins = $event eq 'phase' && $data->{name} =~ /\A(?:baseline|conclude)\z/;
        $file = _opened( $path, $name ) if $begins && !$file;
        return if !$file;
        print {$file} splice @lines
          or Test::Mutation::Error::raise( 'file-unwritable', path => $name, reason => "$!" );
        return;
    };
}

sub _opened ( $path, $name ) {
    Test::Mutation::Tree::make( Test::Mutation::Tree::parent($path) );
    open my $file, '>:raw:encoding(UTF-8)', $path
      or Test::Mutation::Error::raise( 'file-unwritable', path => $name, reason => "$!" );
    $file->autoflush(1);
    return $file;
}

1;

__END__

=head1 NAME

Test::Mutation::Report::Events - write the events of a run as JSON Lines

=head1 DESCRIPTION

Each line of the file is a JSON object.
C<event> names the event, C<time> counts the seconds since 1970, and the other keys are the facts of the event.

    phase                       name
    resolved                    files, mutants, and tests as counts
    copy_started
    copy_finished
    baseline_test               test and passed
    line_coverage_started       tests as a count
    line_coverage_test          test and passed
    line_coverage_finished
    baseline_finished           failures, the tests that fail without a mutant
    cache_verification_started  mutants, the ones that the run measures again to check the cache
    mutant_finished             id, path, line, mutator, status, reason, test, and duration in seconds
    finished                    total, valid, score, and counts of each status
    report_written              path

A line leaves out a fact without a value, such as the C<test> that detected a mutant when no test did.
A later release may add events and facts.

=head1 FUNCTIONS

=head2 listener

Takes the path of the file and the name that a message gives it, and returns a listener for the events of L<Test::Mutation::Runner>.
The listener opens the file when the unmodified tests start, so a refused run leaves the file of the run before it.
It holds the earlier events until then and writes each later event at once.

=cut
