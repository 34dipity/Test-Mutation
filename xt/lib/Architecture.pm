package Architecture;
use v5.36;
use PPI;

my $QUALIFIED = qr/[[:alpha:]_]\w*(?:::\w+)+/;

sub _document ($code) {
    return PPI::Document->new( \$code, feature_mods => { signatures => 1 } ) || die "the source does not parse\n";
}

sub _all ( $document, $class ) {
    return @{ $document->find($class) || [] };
}

sub _texts ($document) {
    my @quotes = ( _all( $document, 'PPI::Token::Quote' ), _all( $document, 'PPI::Token::QuoteLike::Words' ) );
    return ( ( map { $_->content } @quotes ), map { join q{}, $_->heredoc } _all( $document, 'PPI::Token::HereDoc' ) );
}

sub _qualified_names ($document) {
    my @code = map { $_->content } _all( $document, 'PPI::Token::Word' ), _all( $document, 'PPI::Token::Symbol' );
    return map { /($QUALIFIED)/g } @code, _texts($document);
}

sub _module_of ( $name, $known ) {
    while ( !$known->{$name} ) {
        $name =~ s/::\w+\z// or return;
    }
    return $name;
}

sub dependencies ( $code, $modules ) {
    my $document = _document($code);
    my %known    = map { $_            => 1 } @$modules;
    my %own      = map { $_->namespace => 1 } _all( $document, 'PPI::Statement::Package' );
    my %named    = map { $_            => 1 } map { _module_of( $_, \%known ) } _qualified_names($document);
    return [ sort grep { !$own{$_} } keys %named ];
}

1;
