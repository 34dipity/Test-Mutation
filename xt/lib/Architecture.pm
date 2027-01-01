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

sub _code_names ($document) {
    my @code = map { $_->content } _all( $document, 'PPI::Token::Word' ), _all( $document, 'PPI::Token::Symbol' );
    return map { /($QUALIFIED)/g } @code;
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
    my @named    = ( _code_names($document), grep { $_ ne $product } map { /($QUALIFIED)/g } _texts($document) );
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

sub _loaded ($document) {
    return grep { length } map { $_->module // q{} } _all( $document, 'PPI::Statement::Include' );
}

sub externals ( $code, $modules ) {
    my $document = _document($code);
    my %known    = map { $_ => 1 } @$modules;
    my %named    = map { $_ => 1 } _code_names($document), _invoked_classes($document), _loaded($document);
    return [ sort grep { !/$LOCAL/ && !defined _module_of( $_, \%known ) } keys %named ];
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
    my $after = $word->snext_sibling;
    return 'code' if $word->content =~ /\A(?:eval|do)\z/ && !( $after && $after->isa('PPI::Structure::Block') );
    return 'code' if $word->content eq 'require'         && !( $after && $after->content =~ /\A[[:alpha:]\d_:.]+\z/ );
    return;
}

sub _effect ($token) {
    return 'process' if $token->isa('PPI::Token::QuoteLike::Backtick') || $token->isa('PPI::Token::QuoteLike::Command');
    return 'file'    if $token->isa('PPI::Token::QuoteLike::Readline');
    return 'file'    if $token->isa('PPI::Token::Operator') && $token->content =~ /\A-[[:alpha:]]\z/;
    return $VARIABLE{ $token->symbol } if $token->isa('PPI::Token::Symbol');
    return                             if !$token->isa('PPI::Token::Word') || !_is_call($token);
    return _computed_code($token) || $FUNCTION{ $token->content };
}

sub effects ($code) {
    my @found;
    for my $token ( _all( _document($code), 'PPI::Token' ) ) {
        my $kind = _effect($token) or next;
        my $name = $token->isa('PPI::Token::Symbol') ? $token->symbol : $token->content;
        push @found, sprintf 'line %d: %s (%s)', $token->line_number, $name, $kind;
    }
    return \@found;
}

1;
