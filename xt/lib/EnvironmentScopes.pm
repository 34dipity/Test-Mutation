package EnvironmentScopes;
use v5.36;
use PPI;

my %ENVIRONMENT = map { $_ => 1 } qw(%ENV %main::ENV %::ENV);

# The names that a `local` gives a new value for its scope stand before its first assignment.
sub _targets ($local) {
    my ( $next, @targets ) = ($local);
    while ( $next = $next->next_sibling ) {
        last if $next->isa('PPI::Token::Operator')  && $next->content eq '=';
        last if $next->isa('PPI::Token::Structure') && $next->content eq ';';
        push @targets, $next                                        if $next->isa('PPI::Token::Symbol');
        push @targets, @{ $next->find('PPI::Token::Symbol') || [] } if $next->isa('PPI::Structure::List');
    }
    return @targets;
}

# Each line where a `local` restores a name of %ENV at the end of its scope.
# A `local` of the glob replaces the hash without the magic of the process environment, so it restores nothing there.
sub sites ($code) {
    my $document = PPI::Document->new( \$code, feature_mods => { signatures => 1 } )
      or die "the module does not parse\n";
    my @locals = grep { $_->content eq 'local' } @{ $document->find('PPI::Token::Word') || [] };
    return [
        map { $_->line_number } grep {
            grep { $ENVIRONMENT{ $_->symbol } }
              _targets($_)
        } @locals
    ];
}

1;
