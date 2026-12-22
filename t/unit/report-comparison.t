use v5.36;
use Test2::V0;
use lib 't/contract/lib';
use Samples;
use Test::Mutation::Mutant;

sub addition ( $status, $line, $start, $column ) {
    my ($entry) = Samples::result( statuses => [$status] )->entries->@*;
    my %place = ( from => [ $line, $column ], to => [ $line, $column + 1 ], scope => [ $line, $line ] );
    my %span  = ( id   => sprintf( '%012x', $start ), start => $start, end => $start + 1 );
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

sub told ( $before, $after ) {
    my $changes = Test::Mutation::Report::Comparison::changes( before => $before, after => $after );
    return [ map { [ $_->{change}, map { $_ && $_->{mutant}->from->[0] } $_->@{qw(before after)} ] } $changes->@* ];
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

done_testing;
