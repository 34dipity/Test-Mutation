package TypeContractGate;
use v5.36;
use PPI;

my %EXEMPT    = map { $_ => 1 } qw(BUILD BUILDARGS DEMOLISH);
my %CONTAINER = map { $_ => 1 } qw(ArrayRef HashRef);

sub _document ($code) {
    return PPI::Document->new( \$code, feature_mods => { signatures => 1 } ) || die "the code does not parse\n";
}

sub _has_key ( $statement, $key ) {
    my $words = $statement->find( sub { $_[1]->isa('PPI::Token::Word') && $_[1]->content eq $key } );
    return scalar grep {
        my $next = $_->snext_sibling;
        $next && $next->isa('PPI::Token::Operator') && $next->content eq '=>'
    } @{ $words || [] };
}

sub _public_subs ($document) {
    return grep {
        my $name = $_->name;
        defined $name && $name !~ /\A_/ && !$EXEMPT{$name} && !$_->isa('PPI::Statement::Scheduled')
    } @{ $document->find('PPI::Statement::Sub') || [] };
}

sub _declarations ( $document, $word ) {
    return grep {
        my $first = $_->schild(0);
        $first && $first->isa('PPI::Token::Word') && $first->content eq $word
    } @{ $document->find('PPI::Statement') || [] };
}

sub _names ($token) {
    return $token->literal if $token->isa('PPI::Token::QuoteLike::Words');
    return $token->string  if $token->isa('PPI::Token::Quote');
    return $token->isa('PPI::Token::Word') ? $token->content : ();
}

sub _declared ($statement) {
    my ( undef, @parts ) = $statement->schildren;
    @parts = map { $_->schildren } $parts[0]->schildren if @parts && $parts[0]->isa('PPI::Structure::List');
    my @naming;
    for my $part (@parts) {
        last if $part->isa('PPI::Token::Operator');
        push @naming, $part;
    }
    return map { _names($_) } map { $_->tokens } @naming;
}

sub violations ( $code, @callbacks ) {
    my $document  = _document($code);
    my %callbacks = map { $_ => 1 } @callbacks;
    my ( %signature, @violations );
    for my $statement ( _declarations( $document, 'signature_for' ) ) {
        my $state = _has_key( $statement, 'returns' ) ? 'complete' : 'partial';
        $signature{$_} = $state for _declared($statement);
    }
    for my $statement ( grep { !_has_key( $_, 'isa' ) } _declarations( $document, 'has' ) ) {
        push @violations, map { "the attribute $_ has no isa type" } _declared($statement);
    }
    for my $name ( map { $_->name } _public_subs($document) ) {
        next if $callbacks{$name};
        push @violations,
           !$signature{$name}              ? "$name has no signature_for declaration"
          : $signature{$name} eq 'partial' ? "the signature_for declaration of $name has no returns type"
          :                                  ();
    }
    return \@violations;
}

# A container without the type of its elements and a value of any type name a type and check no shape.
# The types of a signature often stand in a variable of the file, so every use in the code counts.
sub loose_types ($code) {
    my %count;
    for my $word ( @{ _document($code)->find('PPI::Token::Word') || [] } ) {
        my $name = $word->content;
        next if !$CONTAINER{$name} && $name ne 'Any';
        my $next   = $word->snext_sibling;
        my $holder = $word->parent;
        $holder = $holder->parent if $holder->isa('PPI::Statement::Expression');
        next if $holder->isa('PPI::Structure::Subscript');
        next if $next             && $next->isa('PPI::Token::Operator') && $next->content eq '=>';
        next if $CONTAINER{$name} && $next                              && $next->isa('PPI::Structure::Constructor');
        $count{ $name eq 'Any' ? 'Any' : "bare $name" }++;
    }
    return [ map { "$count{$_} $_" } sort keys %count ];
}

# A class of Moo refuses an argument that names none of its attributes only when it composes the role that checks them.
sub value_role ($code) {
    my $document = _document($code);
    my $moo      = grep { $_->module eq 'Moo' } @{ $document->find('PPI::Statement::Include') || [] };
    return [] if !$moo;
    my @roles = map { _names($_) } map { $_->tokens } _declarations( $document, 'with' );
    return ['composes no Value role'] if !grep { $_ eq 'Test::Mutation::Value' } @roles;
    my $named = $document->find_first(
        sub { $_[1]->isa('PPI::Token') && $_[1]->significant && $_[1]->content =~ /\bBUILDARGS\b/ } );
    return $named ? ['names BUILDARGS, which belongs to the Value role'] : [];
}

sub counts ($code) {
    my $document   = _document($code);
    my @attributes = _declarations( $document, 'has' );
    my @signatures = _declarations( $document, 'signature_for' );
    return { attributes => scalar @attributes, signatures => scalar @signatures };
}

1;
