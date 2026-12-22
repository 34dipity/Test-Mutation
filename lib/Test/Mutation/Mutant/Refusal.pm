package Test::Mutation::Mutant::Refusal;
use v5.36;
use Types::Standard qw(ArrayRef Enum Str);
use Type::Params    qw(signature_for);

our $VERSION = '0.001';

my @RULES = (
    [ 'unresolved-call' => 'the file resolves no function of the other name' ],
    [ 'same-text'       => 'the replacement equals the original text' ],
    [ 'line-count'      => 'the replacement has another number of lines' ],
    [ 'here-document'   => 'the change cuts a here-document' ],
    [ 'declaration'     => 'the change removes a declaration that later code names' ],
    [ 'final-value'     => 'the statement is a value alone, such as the true value that ends a module' ],
    [ 'same-result'     => 'another change leaves the same text' ],
    [ 'same-code'       => 'another change compiles to the same code' ],
);
my @NAMES  = map { $_->[0] } @RULES;
my %REASON = map { $_->@* } @RULES;

signature_for rules => ( positional => [], returns => ArrayRef [Str] );

sub rules () {
    return [@NAMES];
}

signature_for reason => ( positional => [ Enum [@NAMES] ], returns => Str );

sub reason ($rule) {
    return $REASON{$rule};
}

1;

__END__

=head1 NAME

Test::Mutation::Mutant::Refusal - the rules that refuse a proposed change, each with its reason

=head1 SYNOPSIS

    my $reason = Test::Mutation::Mutant::Refusal::reason( $rejected->{rule} );

=head1 DESCRIPTION

L<Test::Mutation::Mutant::Generator> makes no mutant of a change that a rule refuses.
L<Test::Mutation::Types/Rejected> records such a change with the name of its rule.

=head1 FUNCTIONS

=head2 rules

Returns the names of the rules in the order in which the generator asks them.

=head2 reason

Returns the reason why a rule refuses a change.

=cut
