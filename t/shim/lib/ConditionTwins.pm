package ConditionTwins;
use strict;
use warnings;

# Each case pairs the swapped keyword of a condition with the negation of the whole condition.
# A skipped case is one where the generator keeps the swap and leaves the negation out, so the two must compile alike.
# A distinct case is one where perl compiles the two apart, so the generator must keep both.
# The remaining cases keep both mutants on the safe side, though the deparser may print them alike.

# The earliest release that folds every skipped case, which the generator names as well.
our $FOLDED_FROM = 5.026;

my %PLACE = (
    followed => "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    BODY\n    return 2;\n}\n1;\n",
    last     => "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    BODY\n}\n1;\n",
    loop     => "sub f {\n    my ( \$y, %h ) = \@_;\n    for my \$x (\@_) {\n        BODY\n    }\n}\n1;\n",
    counted  =>
      "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    for ( my \$i = 0 ; \$i < \$y ; \$i++ ) {\n        BODY\n    }\n}\n1;\n",
    repeated  => "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    while ( \$y-- ) {\n        BODY\n    }\n}\n1;\n",
    continued =>
      "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    while ( \$y-- ) {\n        h();\n    }\n    continue {\n        BODY\n    }\n}\n1;\n",
    nested =>
      "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    if (\$y) {\n        if (\$h{a}) {\n            BODY\n        }\n    }\n    return 2;\n}\n1;\n",
    declared => "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    BODY\n    sub h { 1 }\n}\n1;\n",
    emptied  => "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    BODY\n    ;\n}\n1;\n",
    included => "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    BODY\n    use strict;\n}\n1;\n",
    ended    => "my ( \$x, \$y, %h );\nBODY\n__END__\nx\n",
    packaged => "my ( \$x, \$y, %h );\nBODY\npackage Other;\n",
    branch   => "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    if (\$y) {\n        BODY\n    }\n    return 2;\n}\n1;\n",
    valued   => "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    if (\$y) {\n        BODY\n    }\n}\n1;\n",
    block    =>
      "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    my \$r = do {\n        BODY\n    };\n    return \$r;\n}\n1;\n",
    guarded     => "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    eval {\n        BODY\n    };\n    return 2;\n}\n1;\n",
    bare        => "sub f {\n    my ( \$x, \$y, %h ) = \@_;\n    {\n        BODY\n    }\n    return 2;\n}\n1;\n",
    file        => "my ( \$x, \$y, %h );\nBODY\n1;\n",
    end         => "my ( \$x, \$y, %h );\nBODY\n",
    begun       => "sub g { 1 }\nmy ( \$x, \$y, %h );\nBEGIN {\n    BODY\n    \$y = 2;\n}\n1;\n",
    unitchecked => "sub g { 1 }\nmy ( \$x, \$y, %h );\nUNITCHECK {\n    BODY\n    \$y = 2;\n}\n1;\n",
    checked     => "sub g { 1 }\nmy ( \$x, \$y, %h );\nCHECK {\n    BODY\n    \$y = 2;\n}\n1;\n",
    initialized => "sub g { 1 }\nmy ( \$x, \$y, %h );\nINIT {\n    BODY\n    \$y = 2;\n}\n1;\n",
    finished    => "sub g { 1 }\nmy ( \$x, \$y, %h );\nEND {\n    BODY\n    \$y = 2;\n}\n1;\n",
    imported    => "sub g { 1 }\nmy ( \$x, \$y, %h );\nuse constant C => do {\n    BODY\n    2;\n};\n1;\n",
);

my @CASES = (
    [
        skip => followed => 'a modifier with a definedness test',
        'return 1 unless defined $x;', 'return 1 if defined $x;', 'return 1 unless !defined $x;'
    ],
    [ skip => followed => 'a modifier with a negation',     'g() if !$x;',    'g() unless !$x;',    'g() if $x;' ],
    [ skip => followed => 'a modifier with a low negation', 'g() if not $x;', 'g() unless not $x;', 'g() if  $x;' ],
    [
        skip => followed => 'a modifier with a match',
        'g() if $x =~ /a/;', 'g() unless $x =~ /a/;', 'g() if $x !~ /a/;'
    ],
    [
        skip => followed => 'a modifier with a negated match',
        'g() unless $x !~ /a/;', 'g() if $x !~ /a/;', 'g() unless $x =~ /a/;'
    ],
    [ skip => followed => 'a modifier with a return', 'return 1 if !$x;', 'return 1 unless !$x;', 'return 1 if $x;' ],
    [
        skip => followed => 'a compound with a negation',
        'if ( !$x ) { g() }', 'unless ( !$x ) { g() }', 'if ( $x ) { g() }'
    ],
    [
        skip => followed => 'a compound unless with a definedness test',
        'unless ( defined $x ) { g() }', 'if ( defined $x ) { g() }', 'unless ( !defined $x ) { g() }'
    ],
    [
        skip => followed => 'a compound with an existence test',
        'if ( exists $h{a} ) { g() }', 'unless ( exists $h{a} ) { g() }', 'if ( !exists $h{a} ) { g() }'
    ],
    [
        skip => followed => 'a compound with a file test',
        'if ( -e $x ) { g() }', 'unless ( -e $x ) { g() }', 'if ( !-e $x ) { g() }'
    ],
    [
        skip => followed => 'a compound with a context test',
        'if ( wantarray ) { g() }', 'unless ( wantarray ) { g() }', 'if ( !wantarray ) { g() }'
    ],
    [
        skip => followed => 'a low negation of two terms',
        'if ( not $x && $y ) { g() }', 'unless ( not $x && $y ) { g() }', 'if (  $x && $y ) { g() }'
    ],
    [
        skip => followed => 'a negation of a parenthesized pair',
        'if ( !( $x && $y ) ) { g() }', 'unless ( !( $x && $y ) ) { g() }', 'if ( ( $x && $y ) ) { g() }'
    ],
    [ skip => followed => 'a compound with an empty block', 'if ( !$x ) { }', 'unless ( !$x ) { }', 'if ( $x ) { }' ],
    [
        skip => loop => 'the last statement of a loop',
        'g() unless defined $x;', 'g() if defined $x;', 'g() unless !defined $x;'
    ],
    [
        skip => followed => 'a modifier with a core definedness test',
        'return 1 unless CORE::defined $x;', 'return 1 if CORE::defined $x;', 'return 1 unless !CORE::defined $x;'
    ],
    [
        skip => followed => 'a compound with a core context test',
        'if ( CORE::wantarray ) { g() }', 'unless ( CORE::wantarray ) { g() }', 'if ( !CORE::wantarray ) { g() }'
    ],
    [ skip     => counted  => 'the last statement of a counted loop',  'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ skip     => repeated => 'the last statement of a while loop',    'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ skip     => nested   => 'the last statement of a nested branch', 'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ skip     => branch   => 'the last statement of a branch',        'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ distinct => declared => 'a statement before a sub declaration',  'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ distinct => emptied  => 'a statement before an empty statement', 'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ distinct => included => 'a statement before a use',              'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [
        distinct => followed => 'a negation of a low negation',
        'g() if !not $x;', 'g() unless !not $x;', 'g() if not $x;'
    ],
    [
        distinct => followed => 'a low negation of a negation',
        'g() if not !$x;', 'g() unless not !$x;', 'g() if  !$x;'
    ],
    [ keep => continued => 'the last statement of a continue block', 'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ keep => ended     => 'a statement before the end of the code', 'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ keep => packaged  => 'a statement before a package',           'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ skip => file      => 'a statement of the file',                'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ distinct => last  => 'the value of a sub',                     'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [
        distinct => last => 'a compound as the value of a sub',
        'if ( !$x ) { g() }', 'unless ( !$x ) { g() }', 'if ( $x ) { g() }'
    ],
    [ distinct => valued => 'the value of a branch',   'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ distinct => block  => 'the value of a do block', 'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [
        distinct => followed => 'a compound with an else block',
        'if ( !$x ) { g() } else { h() }', 'unless ( !$x ) { g() } else { h() }', 'if ( $x ) { g() } else { h() }'
    ],
    [
        distinct => followed => 'a compound with an elsif block',
        'if ( !$x ) { g() } elsif ( $y ) { h() }', 'unless ( !$x ) { g() } elsif ( $y ) { h() }',
        'if ( $x ) { g() } elsif ( $y ) { h() }'
    ],
    [
        distinct => followed => 'a negation of the first term',
        'g() if !$x && $y;', 'g() unless !$x && $y;', 'g() if $x && $y;'
    ],
    [
        distinct => followed => 'a definedness test of the first term',
        'g() if defined $x && $y;', 'g() unless defined $x && $y;', 'g() if !defined $x && $y;'
    ],
    [
        distinct => followed => 'a match of the first term',
        'g() if $x =~ /a/ && $y;', 'g() unless $x =~ /a/ && $y;', 'g() if $x !~ /a/ && $y;'
    ],
    [
        distinct => followed => 'a negation of a comparison operand',
        'g() if !$x == 1;', 'g() unless !$x == 1;', 'g() if $x == 1;'
    ],
    [ distinct => followed => 'a double negation', 'g() if !!$x;', 'g() unless !!$x;', 'g() if !$x;' ],
    [
        distinct => followed => 'a negation of a parenthesized negation',
        'g() if !( !$x );', 'g() unless !( !$x );', 'g() if ( !$x );'
    ],
    [
        distinct => followed => 'a low negation of a parenthesized negation',
        'g() if not( !$x );', 'g() unless not( !$x );', 'g() if ( !$x );'
    ],
    [
        distinct => followed => 'a negation of a parenthesized low negation',
        'g() if !( not $x );', 'g() unless !( not $x );', 'g() if ( not $x );'
    ],
    [
        distinct => followed => 'a negation behind two pairs of parentheses',
        'g() if !( ( !$x ) );', 'g() unless !( ( !$x ) );', 'g() if ( ( !$x ) );'
    ],
    [
        distinct => followed => 'a compound with a negation of a parenthesized negation',
        'if ( !( !$x ) ) { g() }', 'unless ( !( !$x ) ) { g() }', 'if ( ( !$x ) ) { g() }'
    ],
    [
        distinct => followed => 'a negation of a parenthesized negated match',
        'g() if !( $x !~ /a/ );', 'g() unless !( $x !~ /a/ );', 'g() if ( $x !~ /a/ );'
    ],
    [
        distinct => followed => 'a low negation of a negated match',
        'g() if not $x !~ /a/;', 'g() unless not $x !~ /a/;', 'g() if  $x !~ /a/;'
    ],
    [
        distinct => followed => 'a negation of two negated terms',
        'g() if !( !$x || !$y );', 'g() unless !( !$x || !$y );', 'g() if ( !$x || !$y );'
    ],
    [
        distinct => followed => 'a negation of a constant before a negated term',
        'g() if !( 1 && !$x );', 'g() unless !( 1 && !$x );', 'g() if ( 1 && !$x );'
    ],
    [
        keep => followed => 'a negation of a pair that ends in a negated term',
        'g() if !( $x && !$y );', 'g() unless !( $x && !$y );', 'g() if ( $x && !$y );'
    ],
    [
        keep => followed => 'a negation of a call with a negated argument',
        'g() if !h( !$x );', 'g() unless !h( !$x );', 'g() if h( !$x );'
    ],
    [
        skip => followed => 'a negation of a search whose block negates',
        'g() if !grep { !$_ } $x, $y;', 'g() unless !grep { !$_ } $x, $y;', 'g() if grep { !$_ } $x, $y;'
    ],
    [
        skip => followed => 'a negation of a parenthesized inequality',
        'g() if !( $x != 1 );', 'g() unless !( $x != 1 );', 'g() if ( $x != 1 );'
    ],
    [ distinct => followed => 'a loop modifier', 'g() while !$x;',                  'g() until !$x;', 'g() while $x;' ],
    [ keep     => guarded  => 'the last statement of an eval block', 'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ keep     => end      => 'the last statement of the file',      'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ keep     => bare     => 'the last statement of a bare block',  'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [
        skip => followed => 'a modifier with a parenthesized negation',
        'g() if ( !$x );', 'g() unless ( !$x );', 'g() if ( $x );'
    ],
    [
        distinct => followed => 'a parenthesized negation before another term',
        'g() if ( !$x ) && ( !$y );', 'g() unless ( !$x ) && ( !$y );', 'g() if ( $x ) && ( !$y );'
    ],
    [
        distinct => followed => 'a parenthesized low negation before another term',
        q[g() if ( not defined $x ) or ( $y eq 'a' );], q[g() unless ( not defined $x ) or ( $y eq 'a' );],
        q[g() if (  defined $x ) or ( $y eq 'a' );]
    ],
    [
        distinct => followed => 'a parenthesized definedness test before another term',
        'g() if ( defined $x ) && $y;', 'g() unless ( defined $x ) && $y;', 'g() if ( !defined $x ) && $y;'
    ],
    [ skip => initialized => 'a statement of an INIT block',     'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ skip => finished    => 'a statement of an END block',      'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ keep => begun       => 'a statement of a BEGIN block',     'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ keep => unitchecked => 'a statement of a UNITCHECK block', 'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ keep => checked     => 'a statement of a CHECK block',     'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [ keep => imported    => 'a statement of a use statement',   'g() if !$x;', 'g() unless !$x;', 'g() if $x;' ],
    [
        keep => followed => 'a parenthesized condition',
        'if ( ( !$x ) ) { g() }', 'unless ( ( !$x ) ) { g() }', 'if ( ( $x ) ) { g() }'
    ],
    [
        keep => followed => 'a condition on the next line',
        "g() if\n      !\$x;", "g() unless\n      !\$x;", "g() if\n      \$x;"
    ],
);

# Each case as a hash: its expectation, its name, and the original, swapped, and negated text of a whole file.
sub cases {
    my @cases;
    for my $case (@CASES) {
        my ( $expect, $place, $name, @bodies ) = @{$case};
        my %case = ( expect => $expect, name => "$name ($place)" );
        for my $key (qw(original swapped negated)) {
            my $text = $PLACE{$place};
            my $body = shift @bodies;
            $text =~ s/BODY/$body/;
            $case{$key} = $text;
        }
        push @cases, \%case;
    }
    return @cases;
}

1;
