use v5.36;
use Test2::V0;
use lib 't/lib';
use OverloadedAmount;
use TiedCounter;

# The arithmetic mutator yields no mutant for zero added or subtracted, or for one as a factor, a divisor, or an exponent.
# The assignment mutator yields none for the same operands of the compound assignments.
# That rule is sound when the operator and its replacement give the same value for every operand.

no warnings qw(numeric uninitialized);

my $infinity      = 9**9**9;
my $not_a_number  = -$infinity / $infinity;
my $negative_zero = -0.0;
my @values        = (
    0,       1, -1, 7, 9_007_199_254_740_993, -9_007_199_254_740_993, 1.5, -2.25, 1e308, 1e-308, $infinity, -$infinity,
    '12abc', 'abc', q{}, undef, '0 but true', '0E0', '1e3', 18_446_744_073_709_551_615, ' 42 ', '0x10', $not_a_number,
);

sub shown ($value) {
    return sprintf '%s|%.17g', $value, $value;
}

for my $value ( @values, $negative_zero ) {
    my $name = defined $value ? "'$value'" : 'undef';
    is shown( $value + 0 ), shown( $value - 0 ), "$name plus zero equals $name minus zero";
    is shown( $value**1 ),  shown( $value * 1 ), "$name to the power of one equals $name times one";
}

for my $value (@values) {
    my $name = defined $value ? "'$value'" : 'undef';
    is shown( $value * 1 ), shown( $value / 1 ), "$name times one equals $name over one";
}

is [ sprintf( '%g', $negative_zero * 1 ), sprintf( '%g', $negative_zero / 1 ) ], [ '0', '-0' ],
  'negative zero is the one operand that tells a factor of one from a divisor of one';

# Each code reference applies one compound assignment to the variable that its argument refers to.
my %assign = (
    '+= 0'  => sub ($target) { $$target += 0; return },
    '-= 0'  => sub ($target) { $$target -= 0; return },
    '*= 1'  => sub ($target) { $$target *= 1; return },
    '/= 1'  => sub ($target) { $$target /= 1; return },
    '**= 1' => sub ($target) { $$target **= 1; return },
);

sub stored ( $assignment, $value ) {
    my $target = $value;
    $assign{$assignment}->( \$target );
    return $target;
}

my @everywhere = ( [ '+= 0', '-= 0' ], [ '**= 1', '*= 1' ] );
for my $value ( @values, $negative_zero ) {
    my $name = defined $value ? "'$value'" : 'undef';
    for my $pair (@everywhere) {
        is shown( stored( $pair->[0], $value ) ), shown( stored( $pair->[1], $value ) ),
          "$name $pair->[0] stores what $name $pair->[1] stores";
    }
}

for my $value (@values) {
    my $name = defined $value ? "'$value'" : 'undef';
    is shown( stored( '*= 1', $value ) ), shown( stored( '/= 1', $value ) ), "$name *= 1 stores what $name /= 1 stores";
}

# use integer truncates the operands and results of addition, subtraction, multiplication, and division, but not of the power operator.
# The mutators therefore keep the change from one as an exponent to one as a factor inside its scope.
{
    use integer;
    for my $value ( 0, 1, -1, 7, -7, 1.5, -2.25, '12abc', ' 42 ', '1e3' ) {
        my ( $added, $subtracted, $multiplied, $divided ) = ($value) x 4;
        $added      += 0;
        $subtracted -= 0;
        $multiplied *= 1;
        $divided    /= 1;
        is [ $value + 0, $value * 1, $added, $multiplied ], [ $value - 0, $value / 1, $subtracted, $divided ],
          "under use integer '$value' gives the same value for zero added or subtracted and one as a factor or a divisor";
    }
    my $fractional = 1.5;
    my $raised     = $fractional;
    my $multiplied = $fractional;
    $raised **= 1;
    $multiplied *= 1;
    is [ $fractional**1, $fractional * 1, $raised, $multiplied ], [ 1.5, 1, 1.5, 1 ],
      'under use integer one as an exponent keeps a fraction that one as a factor drops';
}

# A tied scalar fetches and stores the same number of times for each operator of an idle pair.
for my $pair ( @everywhere, [ '*= 1', '/= 1' ] ) {
    my @observed;
    for my $assignment (@$pair) {
        my $counter = tie my $target, 'TiedCounter', ' 42 ';
        $assign{$assignment}->( \$target );
        push @observed, [ $counter->@{qw(value fetches stores)} ];
        undef $counter;
        untie $target;
    }
    is $observed[0], $observed[1], "a tied scalar sees the same reads, writes, and value for $pair->[0] and $pair->[1]";
}

# An object whose arithmetic overloads keep the identities stores the same value, as the compound forms fall back on them.
for my $pair ( @everywhere, [ '*= 1', '/= 1' ] ) {
    my ( $original, $replaced ) = map { stored( $_, OverloadedAmount->new(7) ) } @$pair;
    is "$original", "$replaced",
      "an object with arithmetic overloads stores the same value for $pair->[0] and $pair->[1]";
}

done_testing;
