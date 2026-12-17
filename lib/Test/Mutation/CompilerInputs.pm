use 5.010;

package Test::Mutation::CompilerInputs;
use strict;
use warnings;
use Fcntl      qw(O_CREAT O_EXCL O_WRONLY);
use File::Spec ();

our $VERSION = '0.001';

my $WINDOWS_CODE_PAGE;
my $WINDOWS_PATH_FILE;
my $WINDOWS_ENCODING;
my $path_dependency;
my ($record) = ( $ENV{TEST_MUTATION_COMPILER_INPUTS} || q{} ) =~ /\A(.*)\z/s;
{
    local $! = 0;
    if ( length($record) && lstat $record ) {
        $record = q{} unless -f _ && unlink $record;
    }
}
my $initial       = _directories(@INC);
my $operands      = $ENV{TEST_MUTATION_COMPILER_READS} || q{};
my $initial_reads = _opened( \%ENV );
my $recorded;
my $input_bytes;
my $configuration = _configuration();

# A portable Perl loads its configuration through modules of its distribution, and one of them reads a file.
sub _configuration {
    my %earlier = %INC;
    require Config;
    my %configured = map { $_ => 1 } grep { !exists $earlier{$_} } keys %INC;
    return \%configured;
}

sub _absolute {
    my ($path) = @_;
    return unless defined $path;
    if ( $^O eq 'MSWin32' ) {
        _load_windows_path();
        return Test::Mutation::Windows::LexicalPath::absolute( $path, \&_windows_encoding );
    }
    return join '/', File::Spec->splitdir( File::Spec->rel2abs($path) );
}

sub _load_windows_path {
    my $dependency = defined $WINDOWS_PATH_FILE ? $WINDOWS_PATH_FILE : 'Test/Mutation/Windows/LexicalPath.pm';
    require $dependency;
    $path_dependency = $dependency;
    return;
}

sub _windows_encoding {
    return Test::Mutation::Windows::LexicalPath::encoding( \$WINDOWS_ENCODING, $WINDOWS_CODE_PAGE );
}

sub _directories {
    my @entries = @_;
    my %directories;
    for my $entry (@entries) {
        next if ref $entry;
        my $path = _absolute($entry);
        return unless defined $path;
        $directories{$path} = 1;
    }
    return \%directories;
}

sub _opened {
    my ($environment) = @_;
    my %paths;

    # The mark `q` stands for code that shows no read, and such code can change what another operand names.
    return \%paths unless $operands =~ /[^q,]/;
    for my $operand ( split /,/, $operands ) {
        return unless $operand =~ /\A([ef])((?:[a-f0-9]{2})+)\z/;
        my ( $kind, $name ) = ( $1, pack 'H*', $2 );
        my $path = $kind eq 'e' ? $environment->{$name} : $name;
        return unless defined $path && length $path && -f $path;
        my $absolute = _absolute($path);
        return unless defined $absolute;
        $paths{$operand} = $absolute;
    }
    return \%paths;
}

sub _record {
    return if $recorded || !length $record;
    $recorded = 1;
    local $! = 0;
    my $current = _directories(@INC);
    return unless $initial && $current;
    my %paths         = map { $_ => 1 } grep { !$initial->{$_} } keys %$current;
    my @libraries     = ( keys %$initial, keys %paths );
    my $current_reads = _opened( \%ENV );
    return unless $initial_reads && $current_reads;

    for my $operand ( keys %$initial_reads ) {
        return if $initial_reads->{$operand} ne $current_reads->{$operand};
        $paths{ $current_reads->{$operand} } = 1;
    }
    my $modules = _modules( \@libraries, \%paths, $configuration ) or return;
    my $core    = _directories( @Config::Config{qw(privlibexp archlibexp)} );    ## no critic (Variables::ProhibitPackageVars)
    return unless $core;
    my @lines;
    for my $file ( sort keys %$modules ) {
        push @lines, 'm' . unpack( 'H*', $file ) unless grep { index( $file, "$_/" ) == 0 } keys %$core;
    }
    push @lines, map { unpack( 'H*', $_ ) } sort keys %paths;
    $input_bytes = join "\n", @lines, q{.}, q{};
    return;
}

sub _modules {
    my ( $libraries, $paths, $configured ) = @_;
    my $observer = join( '/', split /::/, __PACKAGE__ ) . '.pm';
    my %modules;
    for my $name ( keys %INC ) {
        my $loaded = $INC{$name};
        next unless defined $loaded;
        return if ref $loaded;
        next   if $configured->{$name};
        next   if defined $path_dependency && $name eq $path_dependency;
        my $file = _absolute($loaded);
        return unless defined $file;
        $modules{$file} = 1 if $name ne $observer;
        next                if grep { index( $file, "$_/" ) == 0 } @$libraries;
        return unless -f $file;
        $paths->{$file} = 1;
    }
    return \%modules;
}

sub _write_record {
    my ($bytes) = @_;
    local $! = 0;
    if ( $^O eq 'MSWin32' ) {

        # Older Windows Perls cannot match an open handle to its name after a failed close.
        my $temporary = "$record.$$";
        sysopen my $out, $temporary, O_WRONLY | O_CREAT | O_EXCL, 0600 or return;
        if ( _write_bytes( $out, $bytes ) ) {
            require Win32API::File;
            return if Win32API::File::MoveFile( $temporary, $record );
        }
        unlink $temporary;
        return;
    }
    sysopen my $out, $record, O_WRONLY | O_CREAT | O_EXCL, 0600 or return;
    my ( $device, $inode ) = stat $out;
    return if _write_bytes( $out, $bytes );
    my ( $named_device, $named_inode ) = lstat $record;
    unlink $record if defined $inode && defined $named_inode && $device == $named_device && $inode == $named_inode;
    return;
}

sub _write_bytes {
    my ( $out, $bytes ) = @_;
    my $written = syswrite $out, $bytes;
    my $closed  = close $out;
    return $closed && defined $written && $written == length $bytes;
}

sub compile {
    my @options = @_;
    return sub {
        _record();
        require B::Deparse;
        return B::Deparse::compile(@options)->();
    };
}

CHECK {
    _record();
    _write_record($input_bytes) if defined $input_bytes;
}

1;

__END__

=head1 NAME

Test::Mutation::CompilerInputs - record external inputs to a standalone Perl compilation

=head1 DESCRIPTION

The driver loads this module in the target Perl before a standalone compilation.
During an equivalence check, the module records the source inputs before calling the target Perl's C<B::Deparse> backend.
The module records additional library directories and modules loaded outside the initial search path.
For known read-only C<open> calls, the target interpreter resolves literal paths and named environment variables.
The driver checks the load-time code of non-core modules before it trusts a file operand read during compilation.
The modules that C<Config> loads belong to the interpreter, so the record leaves them out even when the program loads C<Config> itself.
Requiring any selected file also runs its file-scope code, which a standalone syntax check skips.
The mark C<q> in place of an operand stands for code that shows no read, and it adds no file to the record.
Such code can change what another operand names, so an operand beside the mark leaves no record.
With equivalence checks enabled, cached and reported verdicts share an original compilation when the source may load a module or read a file.
An operand discovered in a loaded module takes a second pass to identify its file.
Reports and shards use the target Perl's C<-c> check to record inputs when equivalence checking is disabled.
Merging shards requires a complete compiler input record.
A compile-time assignment can change a package variable without changing the deparsed program.

=head1 FUNCTIONS

=head2 compile

Accepts the deparser's option strings and returns the callback Perl runs after compiling the source.

=cut
