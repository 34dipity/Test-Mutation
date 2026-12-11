package OverloadedAmount;
use v5.36;

# An amount whose arithmetic overloads keep the identities of plain numbers.
# It defines no compound assignment, so Perl applies each compound form through the binary overload.
use overload
  q{+} => sub ( $self, $other, $swap ) {
    return $self->apply( $other, $swap, sub ( $x, $y ) { return $x + $y } );
  },
  q{-} => sub ( $self, $other, $swap ) {
    return $self->apply( $other, $swap, sub ( $x, $y ) { return $x - $y } );
  },
  q{*} => sub ( $self, $other, $swap ) {
    return $self->apply( $other, $swap, sub ( $x, $y ) { return $x * $y } );
  },
  q{/} => sub ( $self, $other, $swap ) {
    return $self->apply( $other, $swap, sub ( $x, $y ) { return $x / $y } );
  },
  q{**} => sub ( $self, $other, $swap ) {
    return $self->apply( $other, $swap, sub ( $x, $y ) { return $x**$y } );
  },
  q{""} => sub ( $self, $other, $swap ) { return "$self->{amount} units" };

sub new ( $class, $amount ) {
    return bless { amount => $amount }, $class;
}

sub apply ( $self, $other, $swap, $operation ) {
    my $mine   = $self->{amount};
    my $theirs = ref $other ? $other->{amount} : $other;
    return OverloadedAmount->new( $swap ? $operation->( $theirs, $mine ) : $operation->( $mine, $theirs ) );
}

1;
