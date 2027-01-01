package Architecture;
use v5.36;
use List::Util   qw(any sum0);
use Scalar::Util qw(refaddr);
use PPI;

my $QUALIFIED = qr/[[:alpha:]_]\w*(?:::\w+)+/;

sub _document ($code) {
    return $code if ref $code;
    return PPI::Document->new( \$code, feature_mods => { signatures => 1 } ) || die "the source does not parse\n";
}

sub _all ( $document, $class ) {
    return @{ $document->find($class) || [] };
}

sub _texts ($document) {
    my @quotes = ( _all( $document, 'PPI::Token::Quote' ), _all( $document, 'PPI::Token::QuoteLike::Words' ) );
    return ( ( map { $_->content } @quotes ), map { join q{}, $_->heredoc } _all( $document, 'PPI::Token::HereDoc' ) );
}

sub _code_tokens ($document) {
    return ( _all( $document, 'PPI::Token::Word' ), _all( $document, 'PPI::Token::Symbol' ) );
}

sub _code_names (@tokens) {
    return map { /($QUALIFIED)/g } map { $_->content } @tokens;
}

sub _root ($modules) {
    my ($shortest) = sort { length $a <=> length $b } @$modules;
    return ( grep { $_ ne $shortest && index( $_, "${shortest}::" ) != 0 } @$modules ) ? q{} : $shortest;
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
    my $product  = _root($modules);
    my @texts    = grep { $_ ne $product } map { /($QUALIFIED)/g } _texts($document);
    my @named    = ( _code_names( _code_tokens($document) ), @texts );
    my %uses     = map { $_ => 1 } map { _module_of( $_, \%known ) } @named;
    return [ sort grep { !$own{$_} } keys %uses ];
}

my $LOCAL = qr/\A(?:SUPER|CORE|main)::|\A[[:lower:]\d_:]+\z/;

sub _followed_by ( $element, $content ) {
    my $after = $element->snext_sibling;
    return $after && $after->content eq $content ? 1 : 0;
}

sub _invoked_classes ($document) {
    my @classes = grep { $_->content =~ /\A[[:upper:]]\w*\z/ } _all( $document, 'PPI::Token::Word' );
    return map { $_->content } grep { _followed_by( $_, '->' ) } @classes;
}

sub _words_of ($token) {
    return $token->literal if $token->isa('PPI::Token::QuoteLike::Words');
    return $token->isa('PPI::Token::Quote') ? $token->string : ();
}

my %PRAGMA =
  map { $_ => 1 } qw(strict warnings utf8 feature experimental constant integer bytes overload version builtin);

sub _conditional (@given) {
    my $token = shift @given;
    $token = shift @given while $token && $token->content !~ /\A(?:,|=>)\z/;
    my ( $module, undef, @arguments ) = @given;
    return ( $module ? ( _words_of($module), $module->content )[0] : q{}, @arguments );
}

sub _taken ($include) {
    my ( $module, @given ) = ( $include->module // q{}, $include->arguments );
    ( $module, @given ) = _conditional(@given) if $module eq 'if';
    return         if $PRAGMA{ $module =~ s/::.*//r };
    return $module if !@given;
    my @tokens = map { $_->isa('PPI::Node') ? $_->tokens : $_ } @given;
    my @names  = map { _words_of($_) } @tokens;
    return @names if $module =~ /\A(?:parent|base)\z/;
    my @plain    = grep { /\A\w+\z/ } @names;
    my @computed = grep { $_->isa('PPI::Token::Symbol') || $_->isa('PPI::Token::Word') } @tokens;
    return ( ( @plain < @names || @computed ? $module : () ), map { "${module}::$_" } @plain );
}

sub externals ( $code, $modules ) {
    my $document = _document($code);
    my %known    = map  { $_ => 1 } @$modules;
    my @taken    = grep { length } map { _taken($_) } _all( $document, 'PPI::Statement::Include' );
    my %short    = map  { /(\w+)\z/ ? ( $1 => 1 ) : () } @taken;
    my @tokens   = grep { !$_->parent->isa('PPI::Statement::Include') } _code_tokens($document);
    my @called   = grep { !/$LOCAL/ } _code_names(@tokens);
    my %named    = map  { $_ => 1 } @taken, @called, grep { !$short{$_} } _invoked_classes($document);
    return [ sort grep { !defined _module_of( $_, \%known ) } keys %named ];
}

my %FUNCTIONS = (
    file => [
        qw(open close opendir readdir rewinddir telldir seekdir closedir unlink rename mkdir rmdir chmod chown utime),
        qw(stat lstat link symlink readlink truncate flock sysopen sysread syswrite sysseek seek tell eof binmode),
        qw(read readline getc chdir chroot glob fileno fcntl ioctl umask select dbmopen dbmclose),
    ],
    stream  => [qw(print printf say write warn STDIN STDOUT STDERR)],
    process => [
        qw(fork exec system wait waitpid kill exit pipe setpgrp getpgrp getppid getpriority setpriority syscall dump),
        qw(socket socketpair connect bind listen accept send recv shutdown),
    ],
    clock       => [qw(time times localtime gmtime sleep alarm)],
    chance      => [qw(rand srand shuffle)],
    environment => [qw(getlogin getpwnam getpwuid getgrnam getgrgid)],
);
my %VARIABLES = (
    environment => [qw(%ENV @ARGV $0 $$ $^O $^X $^T @INC %INC)],
    process     => [qw(%SIG $? $! $^E)],
    stream      => [ q{$|}, q{$/}, q{$\\}, q{$,}, qw(*STDIN *STDOUT *STDERR) ],
);

sub _kinds (%table) {
    my %kind;
    for my $kind ( keys %table ) {
        $kind{$_} = $kind for $table{$kind}->@*;
    }
    return %kind;
}
my %FUNCTION = _kinds(%FUNCTIONS);
my %VARIABLE = _kinds(%VARIABLES);

sub _plain ($name) {
    return $name =~ s/\A&?CORE::(?=\w+\z)//r =~ s/\A([%\$\@*])main::/$1/r;
}

sub _is_key ($word) {
    my $expression = $word->parent;
    my $structure  = $expression ? $expression->parent : undef;
    return $structure && $structure->isa('PPI::Structure::Subscript') && $expression->schildren == 1 ? 1 : 0;
}

sub _is_call ($word) {
    my $before = $word->sprevious_sibling;
    my $after  = $word->snext_sibling;
    return 0 if $before && $before->content =~ /\A(?:->|sub|use|no)\z/;
    return 0 if $after  && $after->content eq '=>';
    return _is_key($word) ? 0 : 1;
}

sub _computed_code ($word) {
    my ( $name, $after ) = ( _plain( $word->content ), $word->snext_sibling );
    return 'code' if $name =~ /\A(?:eval|do)\z/ && !( $after && $after->isa('PPI::Structure::Block') );
    return 'code' if $name eq 'require'         && !( $after && $after->content =~ /\A[[:alpha:]\d_:.]+\z/ );
    return;
}

sub _is_scoped_hook ($symbol) {
    my $before = $symbol->sprevious_sibling;
    my $key    = $symbol->snext_sibling;
    return 0 if _plain( $symbol->symbol ) ne '%SIG' || !$before || $before->content ne 'local';
    return $key && $key->content =~ /\A[{]\s*__(?:WARN|DIE)__\s*[}]\z/ ? 1 : 0;
}

sub _effect ($token) {
    return 'process' if $token->isa('PPI::Token::QuoteLike::Backtick') || $token->isa('PPI::Token::QuoteLike::Command');
    return 'file'    if $token->isa('PPI::Token::QuoteLike::Readline');
    return 'file'    if $token->isa('PPI::Token::Operator') && $token->content =~ /\A-[[:alpha:]]\z/;
    return _held_by($token) if $token->isa('PPI::Token::Symbol');
    return _done_by($token) if $token->isa('PPI::Token::Word');
    return;
}

sub _held_by ($symbol) {
    my $name = _plain( _variable($symbol) );
    return _is_scoped_hook($symbol) ? undef : $VARIABLE{$name} // $FUNCTION{$name};
}

sub _done_by ($word) {
    return if !_is_call($word);
    return _computed_code($word) // $FUNCTION{ _plain( $word->content ) };
}

sub _variable ($symbol) {
    my $next = $symbol->next_token;
    return $symbol->content eq q{$} && $next && $next->content eq q{,} ? q{$,} : $symbol->symbol;
}

sub effects ($code) {
    my @found;
    for my $token ( _all( _document($code), 'PPI::Token' ) ) {
        my $kind = _effect($token) or next;
        my $name = $token->isa('PPI::Token::Symbol') ? _variable($token) : $token->content;
        push @found, sprintf 'line %d: %s (%s)', $token->line_number, $name, $kind;
    }
    return \@found;
}

my %ASSIGNS = map { $_ => 1 } qw(= += -= *= /= .= x= %= **= ||= &&= //= |= &= ^= <<= >>= ++ --);
my %CHANGES = (
    ( map { $_ => 'the first' } qw(push unshift pop shift splice delete undef) ),
    ( map { $_ => 'each' } qw(local chomp chop ++ --) ),
);

sub _is_anonymous_sub ($block) {
    my $before = $block;
    while ( $before = $before->sprevious_sibling ) {
        return 1 if $before->isa('PPI::Token::Word') && $before->content eq 'sub';
        return 0 if !$before->isa('PPI::Structure')  && !$before->isa('PPI::Token::Prototype');
    }
    return 0;
}

sub _is_in_a_sub ($element) {
    while ( $element = $element->parent ) {
        return 1 if $element->isa('PPI::Statement::Sub') && !$element->isa('PPI::Statement::Scheduled');
        return 1 if $element->isa('PPI::Structure')      && _is_anonymous_sub($element);
    }
    return 0;
}

my %DECLARES = map { $_ => 1 } qw(my our state sub);

sub _declarator ($symbol) {
    my ( $before, $list ) = ( $symbol->sprevious_sibling, $symbol->parent->parent );
    return $before->content if $before && $DECLARES{ $before->content };
    return q{}              if $before && $before->content ne q{,};
    return 'sub'            if $list->isa('PPI::Structure::Signature');
    my $opener = $list->isa('PPI::Structure::List') && $list->sprevious_sibling or return q{};
    return $DECLARES{ $opener->content } ? $opener->content : q{};
}

sub _body_after ($parameters) {
    my $part = $parameters;
    while ( $part = $part->snext_sibling ) {
        return $part if $part->isa('PPI::Structure::Block');
    }
    return $parameters;
}

my @SCOPES = qw(PPI::Structure::Block PPI::Statement::Compound PPI::Document);

sub _reach_of ( $declared, $word ) {
    return ( $declared, _body_after( $declared->parent->parent ) ) if $word eq 'sub';
    my ( $whole, $scope ) = ( $declared->snext_sibling || $declared, $declared->parent );
    until ( any { $scope->isa($_) } @SCOPES ) {
        $whole = $scope if $scope->isa('PPI::Statement');
        $scope = $scope->parent;
    }
    return ( $whole, $scope );
}

sub _declarations ($document) {
    my ( $count, %at, %declared ) = (0);
    $at{ refaddr $_ } = $count++ for $document->tokens;
    for my $symbol ( _all( $document, 'PPI::Token::Symbol' ) ) {
        my $word = _declarator($symbol) or next;
        my ( $from, $to ) = map { $at{ refaddr $_->last_token } } _reach_of( $symbol, $word );
        my $shared = $word eq 'our' || $word ne 'sub' && !_is_in_a_sub($symbol);
        push $declared{ $symbol->symbol }->@*, { from => $from, to => $to, shared => $shared };
    }
    return ( \%at, \%declared );
}

sub _binding ( $symbol, $at, $declared ) {
    my $here  = $at->{ refaddr $symbol };
    my @reach = grep { $_->{from} < $here && $here <= $_->{to} } ( $declared->{ $symbol->symbol } // [] )->@*;
    return $reach[-1] // { shared => index( $symbol->symbol, '::' ) >= 0 };
}

sub _is_cast ($element) {
    return $element && $element->isa('PPI::Token::Cast') && $element->content ne q{\\};
}

sub _is_part ($element) {
    return $element->isa('PPI::Structure::Subscript') || _is_cast($element) || $element->content eq '->';
}

sub _place ( $first, $last ) {
    $first = $first->sprevious_sibling while _is_cast( $first->sprevious_sibling );
    $last  = $last->snext_sibling      while $last->snext_sibling && _is_part( $last->snext_sibling );
    my $block = $first->parent->parent;
    my $whole = !$first->sprevious_sibling && !$last->snext_sibling;
    return ( $first, $last ) if !$whole || !$block->isa('PPI::Structure::Block');
    return _is_cast( $block->sprevious_sibling ) ? _place( $block, $block ) : ( $first, $last );
}

sub _is_edit ($operator) {
    my $edit = $operator->content eq '=~' && $operator->snext_sibling or return 0;
    return 0 if !$edit->isa('PPI::Token::Regexp::Substitute') && !$edit->isa('PPI::Token::Regexp::Transliterate');
    return $edit->get_modifiers->{r} ? 0 : 1;
}

sub _is_changed ($symbol) {
    my ( $first, $last ) = _place( $symbol, $symbol );
    my ( $before, $after, $list ) = ( $first->sprevious_sibling, $last->snext_sibling, $first->parent->parent );
    return 1 if $after  && ( $ASSIGNS{ $after->content } || _is_edit($after) );
    return 1 if $before && $CHANGES{ $before->content };
    return 0 if !$list->isa('PPI::Structure::List');
    return 1 if _followed_by( $list, q{=} );
    my $changed = $CHANGES{ ( $list->sprevious_sibling || return 0 )->content } or return 0;
    return $changed eq 'each' || !$before ? 1 : 0;
}

sub _is_shared_change ( $symbol, $at, $declared ) {
    my $word = _declarator($symbol);
    return $word eq 'state' if $word =~ /\A(?:my|state|sub)\z/;
    return 0 if !_is_changed($symbol) || !_is_in_a_sub($symbol);
    return $word eq 'our' || _binding( $symbol, $at, $declared )->{shared};
}

sub facts ( $code, $modules ) {
    my $document = _document($code);
    my @subs     = grep { !$_->isa('PPI::Statement::Scheduled') } _all( $document, 'PPI::Statement::Sub' );
    return {
        uses    => dependencies( $document, $modules ),
        outside => externals( $document, $modules ),
        effects => effects($document),
        state   => shared_state($document),
        subs    => scalar @subs,
    };
}

sub _layers_of ($map) {
    my %layers;
    for my $layer ( sort keys %$map ) {
        push $layers{$_}->@*, $layer for $map->{$layer}{modules}->@*;
    }
    return \%layers;
}

sub _membership ( $layers, $library ) {
    my @twice = grep { $layers->{$_}->@* > 1 } keys %$layers;
    return (
        ( map { "$_ has no layer" } grep { !$layers->{$_} } keys %$library ),
        ( map { "$_ stands in the map and not in the library" } grep { !$library->{$_} } keys %$layers ),
        ( map { "$_ stands in the layers " . join ' and ', $layers->{$_}->@* } @twice ),
    );
}

sub _is_admitted ( $name, $admitted ) {
    return scalar grep { $name eq $_ || index( $name, "${_}::" ) == 0 } @$admitted;
}

sub _at_its_line ( $what, $read ) {
    my ( $line, $name ) = $read =~ /\Aline (\d+): (.*)\z/;
    return [ "$what $name", " at line $line" ];
}

sub _needs ( $fact, $entry ) {
    return any { _is_admitted( $_, [$entry] ) } ( $fact ? $fact->{outside}->@* : () );
}

sub _unneeded ( $layer, $rule, $library ) {
    my %only  = ( $rule->{only} // {} )->%*;
    my %layer = ( outside => [ map { $_->{outside}->@* } grep { defined } $library->@{ $rule->{modules}->@* } ] );
    my @idle  = grep { !_needs( \%layer, $_ ) } $rule->{outside}->@*;
    my @found = map  { "$layer admits $_, and no module names it" } @idle;
    for my $module ( sort keys %only ) {
        push @found, map { "$layer admits $_ for $module, which names no such module" }
          grep { !_needs( $library->{$module}, $_ ) } $only{$module}->@*;
    }
    return @found;
}

sub _module_findings ( $name, $fact, $layer, $rules, $layers ) {
    my $rule   = $rules->{$layer};
    my %uses   = map  { $_ => 1 } $rule->{uses}->@*;
    my @beyond = grep { $layers->{$_} && !$uses{ $layers->{$_}[0] } } $fact->{uses}->@*;
    my @found  = map  { [ "uses $_", " from $layer into $layers->{$_}[0]" ] } @beyond;
    return @found if !$rule->{pure};
    my @admitted = ( $rule->{outside}->@*, ( $rule->{only}{$name} // [] )->@* );
    my @outside  = grep { !_is_admitted( $_, \@admitted ) } $fact->{outside}->@*;
    return (
        @found,
        ( map { _at_its_line( 'holds the effect', $_ ) } $fact->{effects}->@* ),
        ( map { _at_its_line( 'shares the state', $_ ) } $fact->{state}->@* ),
        ( map { [ "names $_ outside the library", q{} ] } @outside ),
    );
}

sub _listed ($map) {
    my ( %listed, @found );
    for my $departure ( ( $map->{departure} // [] )->@* ) {
        my @keys = map { "$departure->{module} $_" } $departure->{findings}->@*;
        push @found, map { "$_ stands twice in the map" } grep { $listed{$_}++ } @keys;
        push @found, "$departure->{module} lists departures and names nothing that ends them"
          if !length( $departure->{until} // q{} );
    }
    return ( { map { $_ => 0 } keys %listed }, @found );
}

sub _beyond_a_ceiling ( $rules, $library ) {
    my @found;
    for my $layer ( sort grep { defined $rules->{$_}{subs} } keys %$rules ) {
        my $most = $rules->{$layer}{subs};
        my $held = sum0 map { $_->{subs} // 0 } grep { defined } $library->@{ $rules->{$layer}{modules}->@* };
        push @found, "$layer holds $held subs, over the ceiling of $most in the map" if $held > $most;
        push @found, "$layer holds $held subs, and the map still allows $most"       if $held < $most;
    }
    return @found;
}

sub violations ( $map, $library ) {
    my $layers = _layers_of( $map->{layer} );
    my ( $listed, @found ) = _listed($map);
    my %rule = $map->{layer}->%*;
    push @found, _membership( $layers, $library ), _beyond_a_ceiling( \%rule, $library );
    push @found, map { _unneeded( $_, $rule{$_}, $library ) } grep { $rule{$_}{pure} } sort keys %rule;
    for my $name ( grep { $layers->{$_} } keys %$library ) {
        for my $finding ( _module_findings( $name, $library->{$name}, $layers->{$name}[0], \%rule, $layers ) ) {
            my $key = "$name $finding->[0]";
            push @found, $key . $finding->[1] if !exists $listed->{$key};
            $listed->{$key}++ if exists $listed->{$key};
        }
    }
    push @found, map { "$_ in the map and no longer in the source" } grep { !$listed->{$_} } keys %$listed;
    return [ sort @found ];
}

sub _reaches_beyond ( $fact, $kept ) {
    return any { !$kept->{$_} } $fact->{uses}->@*;
}

sub kept ( $map, $library ) {
    my $layers = _layers_of( $map->{layer} );
    my %rule   = $map->{layer}->%*;
    my %kept;
    for my $name ( grep { $layers->{$_} } keys %$library ) {
        my $layer    = $layers->{$name}[0];
        my @findings = _module_findings( $name, $library->{$name}, $layer, \%rule, $layers );
        $kept{$name} = 1 if $rule{$layer}{pure} && !@findings;
    }
    while ( my @lost = grep { _reaches_beyond( $library->{$_}, \%kept ) } keys %kept ) {
        delete @kept{@lost};
    }
    return [ sort keys %kept ];
}

sub shared_state ($code) {
    my $document = _document($code);
    my ( $at, $declared ) = _declarations($document);
    my @changed = grep { _is_shared_change( $_, $at, $declared ) } _all( $document, 'PPI::Token::Symbol' );
    return [ map { sprintf 'line %d: %s', $_->line_number, $_->symbol } @changed ];
}

1;
