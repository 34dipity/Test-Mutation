package Test::Mutation::Report::Events;
use v5.36;
use Cpanel::JSON::XS ();
use IO::Handle       ();
use JSON::PP         ();
use Time::HiRes      ();
use Types::Standard  qw(CodeRef Str);
use Type::Params     qw(signature_for);
use Test::Mutation::Error;
use Test::Mutation::NativePath;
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
        Test::Mutation::NativePath::convert( \%line, \&Test::Mutation::NativePath::to_report, qw(test path failures) );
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
A line leaves out a fact without a value, such as the C<test> that detected a mutant when no test did.
Each path stands in the characters that L<Test::Mutation::NativePath/to_report> returns.
A later release may add events and facts.

=head1 EVENTS

=over

=item C<phase>

The run enters the phase C<name>.

=item C<resolved>

The run counted its C<files>, C<mutants>, and C<tests>.

=item C<copy_started>

The run starts to copy the project.

=item C<copy_finished>

The copy of the project is complete.

=item C<baseline_test>

A C<test> ended without a mutant, and C<passed> tells whether it passed.

=item C<line_coverage_started>

The run starts a number of C<tests> again to record the lines that they reach.

=item C<line_coverage_test>

A C<test> ended while the run recorded its lines, and C<passed> tells whether it passed.

=item C<line_coverage_finished>

The run recorded the lines of its tests.

=item C<baseline_finished>

The unmodified tests ended, and C<failures> lists the names of the ones that failed.

=item C<cache_verification_started>

The run measures the listed C<mutants> again to check the cache.

=item C<mutant_finished>

The mutant C<id> of C<mutator> in C<line> of C<path> has its C<status>, C<reason>, detecting C<test>, and C<duration> in seconds.

=item C<finished>

The run has C<total> mutants, C<valid> ones among them, their C<score>, and C<counts> of each status.

=item C<report_written>

The run wrote the report file C<path>.

=back

=head1 FUNCTIONS

=head2 listener

Takes the path of the file and the name that a message gives it, and returns a listener for the events of L<Test::Mutation::Runner>.
The listener opens the file when the unmodified tests start, so a refused run leaves the file of the run before it.
It holds the earlier events until then and writes each later event at once.

=cut
