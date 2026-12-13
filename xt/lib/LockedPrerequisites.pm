package LockedPrerequisites;
use v5.36;
use Carton::Snapshot         ();
use CPAN::Meta::Requirements ();
use Module::CoreList         ();
use Module::CPANfile         ();

# A machine installs what its platform and its Perl series leave unmet, so no single machine installs every locked distribution.
# These rules read cpanfile.snapshot for each platform and series that the project supports.

my @PLATFORMS = qw(MSWin32 darwin linux);

# Every series installs these phases, and the series that runs the gates installs the development tools as well.
my @INSTALLED = qw(configure build test runtime);

sub _minor ($version) {
    return int( ( $version - 5 ) * 1000 + 0.5 );
}

# The stable series from the oldest that cpanfile admits to the one that runs this code, as Module::CoreList names them.
sub series ($oldest) {
    return [ map { sprintf '5.%03d000', $_ } grep { $_ % 2 == 0 } _minor($oldest) .. _minor($]) ];
}

# One target for each platform and series: what its installs ask for before a distribution adds its own prerequisites.
sub targets ($cpanfile) {
    my @targets;
    for my $platform (@PLATFORMS) {
        my $prereqs = do { local $^O = $platform; Module::CPANfile->load($cpanfile)->prereqs };
        my $oldest  = $prereqs->requirements_for( 'runtime', 'requires' )->requirements_for_module('perl');
        die "$cpanfile names no oldest Perl\n" unless defined $oldest;
        for my $perl ( series($oldest)->@* ) {
            my $wanted = CPAN::Meta::Requirements->new;
            my @phases = ( @INSTALLED, _minor($perl) == _minor($]) ? 'develop' : () );
            $wanted->add_requirements( $prereqs->requirements_for( $_, 'requires' ) ) for @phases;
            push @targets, { platform => $platform, perl => $perl, wanted => $wanted };
        }
    }
    return \@targets;
}

sub distributions ($path) {
    my $snapshot = Carton::Snapshot->new( path => $path );
    $snapshot->load;
    return [ $snapshot->distributions ];
}

sub save ( $path, $distributions ) {
    my $snapshot = Carton::Snapshot->new( path => $path );
    $snapshot->add_distribution($_) for $distributions->@*;
    $snapshot->save;
    return;
}

# Carton takes the first distribution of a snapshot that provides a module, and a snapshot lists them by name.
sub _providers ($distributions) {
    my %provider;
    for my $distribution ( reverse sort { $a->name cmp $b->name } $distributions->@* ) {
        $provider{$_} = $distribution for keys $distribution->provides->%*;
    }
    return \%provider;
}

# What the installs of a target ask for in the end, and the distributions that they pass through.
sub _closure ( $target, $provider ) {
    my $asked = CPAN::Meta::Requirements->new;
    my ( %through, @pending );
    push @pending, $target->{wanted};
    while ( my $requirements = shift @pending ) {
        $asked->add_requirements($requirements);
        for my $module ( $requirements->required_modules ) {
            my $distribution = $provider->{$module} or next;
            next if $through{ $distribution->name }++;
            push @pending, $distribution->requirements;
        }
    }
    return ( $asked, \%through );
}

# A snapshot writes a module without a version as the word undef, and the core list leaves such a version undefined.
sub _held ($version) {
    return defined $version && $version ne 'undef' ? $version : 0;
}

sub _version ( $distribution, $module ) {
    return _held( $distribution->provides->{$module}{version} );
}

# The modules that a target asks for and gets in an accepted version from no distribution and from no core of its series.
sub _gaps ( $target, $provider ) {
    my ($asked) = _closure( $target, $provider );
    my $core = Module::CoreList::find_version( $target->{perl} )
      or die "Module::CoreList knows no Perl $target->{perl}\n";
    my @gaps;
    for my $module ( sort grep { $_ ne 'perl' } $asked->required_modules ) {
        my $distribution = $provider->{$module};
        next if $distribution && $asked->accepts_module( $module, _version( $distribution, $module ) );
        next
          if !$distribution && exists $core->{$module} && $asked->accepts_module( $module, _held( $core->{$module} ) );
        push @gaps, { target => $target, module => $module, asked => $asked };
    }
    return @gaps;
}

sub _named ($gap) {
    my ( $target, $module ) = $gap->@{qw(target module)};
    my $series = '5.' . _minor( $target->{perl} );
    return "$target->{platform} on Perl $series has no locked $module "
      . $gap->{asked}->requirements_for_module($module);
}

# Each prerequisite that some target would take from outside the snapshot.
sub unmet ( $targets, $distributions ) {
    my $provider = _providers($distributions);
    return [ map { _named($_) } map { _gaps( $_, $provider ) } $targets->@* ];
}

# Each distribution that the installs of no target pass through.
sub unreached ( $targets, $distributions ) {
    my $provider = _providers($distributions);
    my %through;
    for my $target ( $targets->@* ) {
        my ( undef, $passed ) = _closure( $target, $provider );
        @through{ keys $passed->%* } = ();
    }
    return [ sort grep { !exists $through{$_} } map { $_->name } $distributions->@* ];
}

sub _shares_a_module ( $one, $other ) {
    return scalar grep { exists $other->provides->{$_} } keys $one->provides->%*;
}

# The first distribution of the new installs that closes a gap of the kept ones, each of them at most once.
sub _next_taken ( $targets, $kept, $new, $tried ) {
    my $provider = _providers($kept);
    for my $gap ( map { _gaps( $_, $provider ) } $targets->@* ) {
        my $module = $gap->{module};
        for my $offered ( sort { $a->name cmp $b->name } grep { exists $_->provides->{$module} } $new->@* ) {
            next if $tried->{ $offered->name };
            next unless $gap->{asked}->accepts_module( $module, _version( $offered, $module ) );
            $tried->{ $offered->name } = 1;
            return $offered;
        }
    }
    return;
}

# Carton records what one machine holds, so its snapshot loses the distributions of the other platforms and series.
# The lock keeps each old distribution while every target accepts it, and takes a new one only for a gap of the kept ones.
# A lock therefore changes what cpanfile asks to change, and drops what no target passes through any longer.
sub merged ( $targets, $old, $new ) {
    my @kept  = $old->@*;
    my %tried = map { $_->name => 1 } @kept;
    while ( my $taken = _next_taken( $targets, \@kept, $new, \%tried ) ) {
        @kept = ( ( grep { !_shares_a_module( $_, $taken ) } @kept ), $taken );
    }
    my %idle = map { $_ => 1 } unreached( $targets, \@kept )->@*;
    return [ sort { $a->name cmp $b->name } grep { !$idle{ $_->name } } @kept ];
}

sub _bytes ($path) {
    open my $handle, '<:raw', $path or die "read $path: $!\n";
    my $bytes = do { local $/ = undef; readline $handle };
    close $handle or die "close $path: $!\n";
    return $bytes;
}

sub _restore ( $path, $bytes ) {
    open my $handle, '>:raw', $path or die "write $path: $!\n";
    print {$handle} $bytes or die "write $path: $!\n";
    close $handle          or die "close $path: $!\n";
    return;
}

sub _complete ( $targets, $locked ) {
    my $unmet = unmet( $targets, $locked );
    die join "\n", 'No distribution of this machine closes these gaps:', ( map { "  $_" } $unmet->@* ),
      "Lock once more on that platform or with a Perl of that series.\n"
      if $unmet->@*;
    return $locked;
}

# Puts back what the snapshot held, or removes what a lock wrote where no snapshot stood.
sub _put_back ( $path, $before ) {
    return _restore( $path, $before ) if defined $before;
    return                            if !-e $path;
    unlink $path or die "remove $path: $!\n";
    return;
}

# Rewrites the snapshot after the install recorded in it what this machine holds.
# A lock that fails leaves the snapshot as it stood, whatever the install or the save wrote before the failure.
sub rewrite ( $path, $cpanfile, $install ) {
    my $before = -f $path ? _bytes($path)        : undef;
    my $old    = -f $path ? distributions($path) : [];
    my $done   = eval {
        $install->();
        my $targets = targets($cpanfile);
        save( $path, _complete( $targets, merged( $targets, $old, distributions($path) ) ) );
        1;
    };
    return if $done;

    # The first failure stays the reported one when the snapshot cannot go back either.
    my $why = $@;
    eval { _put_back( $path, $before ); 1 } or $why .= "The snapshot stays as the failed lock left it: $@";
    die $why;
}

1;
