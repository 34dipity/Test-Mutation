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

# A snapshot writes a module without a version as the word undef, and the core list leaves such a version undefined.
sub _held ($version) {
    return defined $version && $version ne 'undef' ? $version : 0;
}

sub _version ( $distribution, $module ) {
    return _held( $distribution->provides->{$module}{version} );
}

# An install takes a distribution for a request on a Perl that the distribution accepts and in a version that the request accepts.
sub _serves ( $distribution, $module, $requirements, $target ) {
    return 0 if !$distribution->requirements->accepts_module( 'perl', $target->{perl} );
    return $requirements->accepts_module( $module, _version( $distribution, $module ) ) ? 1 : 0;
}

sub _core ($target) {
    my $core = Module::CoreList::find_version( $target->{perl} )
      or die "Module::CoreList knows no Perl $target->{perl}\n";
    return $core;
}

# The core of a series meets a request for a module that it holds in an accepted version.
sub _in_core ( $core, $module, $requirements ) {
    return 0 if !exists $core->{$module};
    return $requirements->accepts_module( $module, _held( $core->{$module} ) ) ? 1 : 0;
}

# The ranges of a module join into one, and two ranges that no version meets leave a clash.
sub _ask ( $found, $asker, $requirements ) {
    for my $module ( grep { $_ ne 'perl' } $requirements->required_modules ) {
        my $range = $requirements->requirements_for_module($module);
        $found->{askers}{$module}{$asker} = $range;
        eval { $found->{asked}->add_string_requirement( $module, $range ); 1 } or $found->{clash}{$module} = 1;
    }
    return;
}

# What the installs of a target ask for in the end, who asks for it, and the distributions that the installs pass through.
# cpm resolves each request on its own: the core of the series meets it, or the distribution of the snapshot has to.
# A distribution that serves no request adds none of its own prerequisites, and the result depends on no order.
sub _closure ( $target, $provider ) {
    my $core    = _core($target);
    my %found   = ( asked => CPAN::Meta::Requirements->new, askers => {}, clash => {}, through => {} );
    my @pending = ( [ 'cpanfile', $target->{wanted} ] );
    while ( my $next = shift @pending ) {
        my ( $asker, $requirements ) = $next->@*;
        _ask( \%found, $asker, $requirements );
        for my $module ( grep { $_ ne 'perl' } $requirements->required_modules ) {
            my $distribution = $provider->{$module} or next;
            my $name         = $distribution->name;
            next if $found{through}{$name} || _in_core( $core, $module, $requirements );
            next if !_serves( $distribution, $module, $requirements, $target );
            $found{through}{$name} = 1;
            push @pending, [ $name, $distribution->requirements ];
        }
    }
    return \%found;
}

# A locked distribution that the Perl of a target cannot run explains the gap of its module.
sub _too_new ( $distribution, $target ) {
    return q{} if !$distribution || $distribution->requirements->accepts_module( 'perl', $target->{perl} );
    my $range = $distribution->requirements->requirements_for_module('perl');
    return ', and ' . $distribution->name . " asks for perl $range";
}

# The modules that a target asks for in ranges that exclude each other, or in a range that its installs leave unmet.
# The local library comes before the core, so a distribution that an install passes through answers for each of its modules.
sub _gaps ( $target, $provider ) {
    my $found = _closure( $target, $provider );
    my $core  = _core($target);
    my ( $asked, $clash, $through ) = $found->@{qw(asked clash through)};
    my @gaps;
    for my $module ( sort $asked->required_modules ) {
        my $distribution = $provider->{$module};
        my $passed       = $distribution && $through->{ $distribution->name };
        my $met = $passed ? _serves( $distribution, $module, $asked, $target ) : _in_core( $core, $module, $asked );
        next if $met && !$clash->{$module};
        push @gaps,
          {
            target => $target,
            module => $module,
            asked  => $asked,
            askers => $found->{askers}{$module},
            clash  => $clash->{$module},
            why    => _too_new( $distribution, $target ),
          };
    }
    return @gaps;
}

sub _named ($gap) {
    my ( $target, $module, $askers ) = $gap->@{qw(target module askers)};
    my $where = "$target->{platform} on Perl 5." . _minor( $target->{perl} );
    return "$where has no locked $module " . $gap->{asked}->requirements_for_module($module) . $gap->{why}
      if !$gap->{clash};
    return "$where asks for versions of $module that exclude each other: " . join ', ',
      map { "$askers->{$_} from $_" } sort keys $askers->%*;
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
        @through{ keys _closure( $target, $provider )->{through}->%* } = ();
    }
    return [ sort grep { !exists $through{$_} } map { $_->name } $distributions->@* ];
}

sub _shares_a_module ( $one, $other ) {
    return scalar grep { exists $other->provides->{$_} } keys $one->provides->%*;
}

# The new distributions that hold the module of a gap in a version that its target takes.
# No version of a module closes a clash.
sub _closing ( $gap, $new ) {
    return if $gap->{clash};
    my ( $module, $asked, $target ) = $gap->@{qw(module asked target)};
    return grep { exists $_->provides->{$module} && _serves( $_, $module, $asked, $target ) } $new->@*;
}

# The version of a module that the installs of this machine use, where a distribution comes before the core of this Perl.
sub _used_here ( $module, $new ) {
    my $holder = _providers($new)->{$module};
    return _version( $holder, $module ) if $holder;
    my $core = _core( { perl => sprintf '5.%03d000', _minor($]) } );
    return exists $core->{$module} ? _held( $core->{$module} ) : undef;
}

sub _refuses ( $range, $module, $version ) {
    return !CPAN::Meta::Requirements->from_string_hash( { $module => $range } )->accepts_module( $module, $version );
}

# The installs of this machine use a version of each module that their own askers accept together.
# A kept distribution whose range refuses that version stands in its way, so the new distributions with its modules replace it.
sub _replacing ( $gap, $kept, $new ) {
    my ( $module, $askers ) = $gap->@{qw(module askers)};
    my $version = _used_here( $module, $new );
    return if !defined $version;
    my @refusing = grep { _refuses( $askers->{ $_->name }, $module, $version ) }
      grep { exists $askers->{ $_->name } } $kept->@*;
    return grep {
        my $offered = $_;
        grep { _shares_a_module( $_, $offered ) } @refusing
    } $new->@*;
}

# The first distribution of the new installs that closes a gap of the kept ones or replaces what holds it open.
# Each new distribution comes at most once.
sub _next_taken ( $targets, $kept, $new, $tried ) {
    my $provider = _providers($kept);
    for my $gap ( map { _gaps( $_, $provider ) } $targets->@* ) {
        for my $offered ( [ _closing( $gap, $new ) ], [ _replacing( $gap, $kept, $new ) ] ) {
            my ($taken) = sort { $a->name cmp $b->name } grep { !$tried->{ $_->name } } $offered->@*;
            next if !$taken;
            $tried->{ $taken->name } = 1;
            return $taken;
        }
    }
    return;
}

# Carton records what one machine holds, so its snapshot loses the distributions of the other platforms and series.
# The lock keeps each old distribution while every target accepts it.
# It takes a new one for a gap of the kept ones, or in place of a kept one whose range refuses what this machine uses.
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
      "Lock once more on a platform or with a Perl of a series that lacks its distribution.\n"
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
