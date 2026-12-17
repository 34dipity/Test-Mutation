use v5.36;
use Test2::V0;
use lib 't/lib', 'xt/lib';
use EnvironmentScopes;
use Gate;
use Library;

# The end of a `local` of %ENV restores an undefined entry, and Perl writes it to the process environment as an empty variable.
# The driver changes %ENV for a scope through Test::Mutation::Environment::scoped, which treats such an entry as a missing name.

subtest 'the gate rejects each form of a scoped name of %ENV' => sub {
    is EnvironmentScopes::sites(<<'PERL'), [ 1 .. 7 ], 'each form counts';
delete local $ENV{PERL5OPT};
delete local @ENV{qw(TMPDIR TMP TEMP)};
local @ENV{ keys %$environment } = values %$environment;
local $ENV{NAME} = 'value';
local %ENV = ();
local ( $ENV{NAME}, $other ) = ( 1, 2 );
local $main::ENV{NAME};
PERL
    is EnvironmentScopes::sites(<<'PERL'), [], 'other forms do not count';
local *ENV = {%ENV};
local $value = $ENV{NAME};
my $read = $ENV{NAME};
local ( $!, $? );
local $SIG{ALRM} = sub { die };
delete $ENV{NAME};
PERL
};

# Each exception names the one scope that its file may hold.
my %allowed = (
    'lib/Test/Mutation/Environment.pm' => 'the sub that treats an undefined entry as a missing name',
    'lib/Test/Mutation/Pool.pm'        => 'a forked child that replaces itself with the test before its scope ends',
    'lib/Test/Mutation/Shim.pm' => 'the shim, which loads no module of the driver and removes undefined entries first',
);
my @files = ( Library::modules()->@*, 'bin/mutation' );
my %found;
for my $file (@files) {
    open my $handle, '<:encoding(UTF-8)', $file or die "read $file: $!";
    my $sites = EnvironmentScopes::sites( do { local $/ = undef; readline $handle } );
    close $handle or die "close $file: $!";
    $found{$file} = scalar @$sites if @$sites;
}
is \%found, { map { $_ => 1 } keys %allowed }, 'a scoped name of %ENV stands only in the sub and the two exceptions';
Gate::checked( 'files', scalar @files, at_least => 33 );

done_testing;
