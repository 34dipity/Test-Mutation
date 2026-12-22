use v5.36;
use Test2::V0;
use lib 't/contract/lib';
use Samples;
use Test::Mutation::Mutant;

sub addition ( $status, $line, $start, $column ) {
    my ($entry) = Samples::result( statuses => [$status] )->entries->@*;
    my %place   = ( from => [ $line, $column ], to => [ $line, $column + 1 ], scope => [ $line, $line ] );
    my %span    = ( id   => sprintf( '%012x', $start ), start => $start, end => $start + 1 );
    return { $entry->%*, mutant => Test::Mutation::Mutant->new( $entry->{mutant}->%*, %place, %span ) };
}

sub report ( $lines, %facts ) {
    my ( $text, @entries ) = (q{});
    for my $number ( keys $lines->@* ) {
        my ( $code, $status ) = $lines->[$number]->@*;
        my $column = 1 + index $code, q{+};
        push @entries, addition( $status, $number + 1, length($text) + $column - 1, $column ) if defined $status;
        $text .= "$code\n";
    }
    return Samples::result( sources => { 'lib/Sample.pm' => $text }, entries => \@entries, %facts );
}

sub line_of ($entry) {
    return $entry && $entry->{mutant}->from->[0];
}

sub told ( $before, $after ) {
    my $changes = Test::Mutation::Report::Comparison::changes( before => $before, after => $after );
    return [ map { [ $_->{change}, line_of( $_->{before} ), line_of( $_->{after} ) ] } $changes->@* ];
}

subtest 'an undetected change keeps its partner after an edit moves its line' => sub {
    my $loaded = eval { require Test::Mutation::Report::Comparison };
    ok $loaded, 'the library compares two reports' or return;
    my $one    = [ 'sub one { $_[0] + 1 }', 'Survived' ];
    my $two    = [ 'sub two { $_[0] + 2 }', 'Survived' ];
    my $before = report( [ $one, $two ] );
    is told( $before, report( [ ['# moved'], [ '    ' . $one->[0], 'Survived' ], $two ] ) ),
      [ [ 'remaining', 1, 2 ], [ 'remaining', 2, 3 ] ], 'each change stands beside its earlier self';
    is told( $before, report( [ [ 'sub two { $_[0] + 3 }', 'Survived' ], $one ] ) ),
      [ [ 'new', undef, 1 ], [ 'remaining', 1, 2 ], [ 'removed', 2, undef ] ],
      'a change on an edited line is new, and its earlier self is gone';
    is told( report( [ $one, $one ] ), report( [ [ q{#} x length $one->[0] ], $one ] ) ),
      [ [ 'remaining', 2, 2 ], [ 'removed', 1, undef ] ],
      'among equal lines the change at the same place comes first';
};

subtest 'each pair of statuses names one change' => sub {
    my @later    = qw(Survived NoCoverage Killed Timeout NoVerdict CompileError Ignored Pending gone);
    my %expected = (
        Survived     => [qw(remaining remaining detected undecided undecided undecided suppressed unmeasured removed)],
        NoCoverage   => [qw(remaining remaining detected undecided undecided undecided suppressed unmeasured removed)],
        Timeout      => [qw(new new detected undecided undecided undecided suppressed unmeasured removed)],
        Killed       => [qw(new new - undecided undecided undecided - - -)],
        NoVerdict    => [qw(new new - undecided undecided - - - -)],
        CompileError => [qw(new new - undecided undecided - - - -)],
        Ignored      => [qw(new new - undecided undecided - - - -)],
        Pending      => [qw(new new - undecided undecided - - - -)],
        gone         => [qw(new new - undecided undecided - - - -)],
    );
    my $on = sub ($status) { report( [ [ 'sub one { $_[0] + 1 }', $status eq 'gone' ? undef : $status ] ] ) };
    for my $earlier ( sort keys %expected ) {
        my @told = map { told( $on->($earlier), $on->($_) )->[0] } @later;
        is [ map { $_ ? $_->[0] : q{-} } @told ], $expected{$earlier}, "after $earlier";
    }
};

subtest 'a report of a part leaves the changes outside it unmeasured' => sub {
    my $before = report( [ [ 'sub one { $_[0] + 1 }', 'Survived' ] ] );
    my $become = sub (%facts) { told( $before, report( [ ['1;'] ], %facts ) )->[0][0] };
    is $become->(), 'removed', 'a report of the whole project shows that the change is gone';
    is $become->( sources => {} ), 'removed', 'so it does without the file of the change';
    is $become->( problems => [ { path => 'lib/Other.pm', problem => 'unreadable' } ] ), 'removed',
      'a problem of another file leaves the change gone';
    is $become->( problems => [ { path => 'lib/Sample.pm', problem => 'unreadable' } ] ), 'unmeasured',
      'the report lacks the mutants of a file with a problem';
    is $become->( selection   => { since => 'main' } ), 'unmeasured', 'it lacks the changes outside the selection';
    is $become->( shard       => '1/2' ),               'unmeasured', 'it lacks the changes of the other parts';
    is $become->( interrupted => 'INT' ), 'unmeasured', 'an interrupted run ends before some of its mutants';
    is $become->( baseline_failures => [ { test => 't/sample.t', output => q{}, errors => q{} } ] ), 'unmeasured',
      'a run with failing original tests measures no mutant';
};

subtest 'each change holds the fingerprint of its site' => sub {
    my $before  = report( [ [ 'sub one { $_[0] + 1 }', 'Survived' ], [ 'sub two { $_[0] + 2 }', 'Survived' ] ] );
    my $after   = report( [ [ 'sub two { $_[0] + 2 }', 'Survived' ] ] );
    my $changes = Test::Mutation::Report::Comparison::changes( before => $before, after => $after );
    my $sites   = sub ($result) {
        my $text = $result->sources->{'lib/Sample.pm'};
        return map { Test::Mutation::Mutant::Fingerprint::of_site( $_->{mutant}, $text ) } $result->entries->@*;
    };
    is [ map { $_->{site} } $changes->@* ], [ $sites->($after), ( $sites->($before) )[0] ],
      'a pair shares one fingerprint, and a change that is gone keeps its own';
};

done_testing;
