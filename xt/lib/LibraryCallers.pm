package LibraryCallers;
use v5.36;
use PPI;

# Perl, Moo, and the interfaces of ties and threads call these names, so no code names them.
# Moo also calls the builder of a lazy attribute, which it names after the attribute.
my %CALLED_BY_PERL = map { $_ => 1 } qw(AUTOLOAD BUILD BUILDARGS CLONE_SKIP DEMOLISH DESTROY TIEHANDLE import unimport);

my $NAME          = qr/[[:alpha:]_]\w*/;
my $END_OF_SOURCE = 9**9**9;

sub _before ($element) {
    my $before = $element->sprevious_sibling;
    return ref $before ? $before->content : q{};
}

sub _after ($element) {
    my $after = $element->snext_sibling;
    return ref $after ? $after->content : q{};
}

sub _position ($element) {
    my ( $line, $column ) = $element->location->@*;
    return $line * 100_000 + $column;
}

# A package statement names its own block, or the rest of the block or of the source that holds the statement.
sub _package_regions ($document) {
    my @regions;
    for my $package ( @{ $document->find('PPI::Statement::Package') || [] } ) {
        my ($block) = grep { $_->isa('PPI::Structure::Block') } $package->schildren;
        my $holder  = $block                        ? $package       : $package->parent;
        my $to      = $holder->isa('PPI::Document') ? $END_OF_SOURCE : _position( $holder->last_token );
        push @regions, { name => $package->namespace, from => _position($package), to => $to };
    }
    return [ sort { $a->{from} <=> $b->{from} } @regions ];
}

# The regions nest or follow one another, so the last region that starts before an element and holds it names its package.
sub _package_of ( $element, $regions ) {
    my $at    = _position($element);
    my $named = 'main';
    for my $region (@$regions) {
        last                     if $region->{from} > $at;
        $named = $region->{name} if $at <= $region->{to};
    }
    return $named;
}

# A word between the braces of a subscript or before a fat comma names a key and no sub.
sub _names_a_key ($word) {
    return 1 if _after($word) eq '=>';
    my $expression = $word->parent;
    my $structure  = $expression ? $expression->parent : undef;
    return 0 unless $structure && $structure->isa('PPI::Structure::Subscript');
    return $expression->schildren == 1 ? 1 : 0;
}

# Perl looks a sub up by a quoted name in a call of can and in a list of imports or exports.
sub _looked_up ($quote) {
    my $statement = $quote->statement;
    return 1 if $statement && $statement->isa('PPI::Statement::Include');
    return 1 if $statement && $statement->content =~ /\A(?:our\s+)?[@]EXPORT(?:_OK)?\b/;
    my $list = $quote->parent ? $quote->parent->parent : undef;
    return $list && $list->isa('PPI::Structure::List') && _before($list) eq 'can' ? 1 : 0;
}

sub _quoted_words ($quote) {
    return $quote->literal if $quote->isa('PPI::Token::QuoteLike::Words');
    return $quote->can('string') ? $quote->string : ();
}

# The surface of one source: the subs that it defines and each way in which its code names a sub.
# A name with its package fits one sub, also inside a text, which can be code for another interpreter.
# A method call and a name that Perl looks up fit a sub of any package, and a bare word fits a sub of its own package.
sub surface ($code) {
    my $document = PPI::Document->new( \$code, feature_mods => { signatures => 1 } )
      or die "the source does not parse\n";
    $document->index_locations;
    my $regions = _package_regions($document);
    my ( $defined, $declares ) = _definitions( $document, $regions );
    my %named = ( qualified => {}, anywhere => {}, bare => {} );
    _name_words( $document, $regions, $declares, \%named );
    _name_texts( $document, \%named );
    return { defined => $defined, map { $_ => [ sort keys $named{$_}->%* ] } keys %named };
}

sub _all ( $document, $class ) {
    return @{ $document->find($class) || [] };
}

# The subs that a source defines, and the place of the name in each definition, which names no caller.
sub _definitions ( $document, $regions ) {
    my ( %defined, %declares );
    for my $sub ( grep { !$_->isa('PPI::Statement::Scheduled') } _all( $document, 'PPI::Statement::Sub' ) ) {
        my $name = $sub->name;
        next unless defined $name && length $name;
        $declares{ _position( $sub->schild(1) ) } = 1;
        next if $CALLED_BY_PERL{ $name =~ s/\A.*:://sr } || $name =~ /(?:\A|::)_build_\w+\z/;
        $defined{ $name =~ /::/ ? $name : _package_of( $sub, $regions ) . "::$name" } = 1;
    }
    return ( [ sort keys %defined ], \%declares );
}

sub _name_words ( $document, $regions, $declares, $named ) {
    for my $word ( _all( $document, 'PPI::Token::Word' ) ) {
        my $content = $word->content;
        next if $declares->{ _position($word) } || _before($word) eq 'signature_for';
        if    ( _before($word) eq '->' ) { $named->{anywhere}{$content}  = 1 }
        elsif ( $content =~ /::/ )       { $named->{qualified}{$content} = 1 }
        elsif ( !_names_a_key($word) )   { $named->{bare}{ _package_of( $word, $regions ) . "::$content" } = 1 }
    }
    for my $symbol ( _all( $document, 'PPI::Token::Symbol' ) ) {
        my ($name) = $symbol->content =~ /\A[&*]($NAME(?:::$NAME)*)\z/ or next;
        if ( $name =~ /::/ ) { $named->{qualified}{$name} = 1 }
        else                 { $named->{bare}{ _package_of( $symbol, $regions ) . "::$name" } = 1 }
    }
    return;
}

sub _name_texts ( $document, $named ) {
    my @quotes = ( _all( $document, 'PPI::Token::Quote' ), _all( $document, 'PPI::Token::QuoteLike::Words' ) );
    $named->{anywhere}{$_} = 1 for grep { /\A$NAME\z/ } map { _quoted_words($_) } grep { _looked_up($_) } @quotes;
    my @texts = ( ( map { $_->content } @quotes ), map { $_->heredoc } _all( $document, 'PPI::Token::HereDoc' ) );
    $named->{qualified}{$_} = 1 for map { /($NAME(?:::$NAME)+)/g } @texts;
    return;
}

# The defined subs that no surface names, in the order of their names.
sub uncalled (@surfaces) {
    my ( %qualified, %anywhere, %bare );
    for my $surface (@surfaces) {
        $qualified{$_} = 1 for $surface->{qualified}->@*;
        $anywhere{$_}  = 1 for $surface->{anywhere}->@*;
        $bare{$_}      = 1 for $surface->{bare}->@*;
    }
    my %defined = map { $_ => 1 } map { $_->{defined}->@* } @surfaces;
    return [ grep { !$qualified{$_} && !$bare{$_} && !$anywhere{s/\A.*:://sr} } sort keys %defined ];
}

# The findings of a library: each sub without a caller and without an entry, and each entry that the reading does not confirm.
sub findings ( $uncalled, $entries ) {
    my %uncalled = map { $_ => 1 } @$uncalled;
    return [
        ( map { "$_ has no caller in the library" } grep { !exists $entries->{$_} } @$uncalled ),
        (
            map  { "the entry $_ names a sub that has a caller or that no module defines" }
            grep { !$uncalled{$_} } sort keys %$entries
        ),
        ( map { "the entry $_ gives no reason" } grep { !length $entries->{$_} } sort keys %$entries ),
    ];
}

1;
