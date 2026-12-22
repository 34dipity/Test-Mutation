use v5.36;
use Test2::V0;
use Cwd         ();
use Digest::SHA ();
use lib 't/lib', 't/e2e/lib', 'xt/lib';
use PhysicalPath;
use Fixture qw(write_file);
use Gate;
use Library                ();
use Test::Mutation::Source ();
use WindowsCheck           ();

subtest 'the native check tests the installed driver and installs the archive' => sub {
    my @steps = WindowsCheck::steps( map { $_ => "<$_>" } qw(archive make modules perl prefix quoted temporary) );
    my @tests = WindowsCheck::tests();
    is [ map { join q{ }, $_->@[ 1 .. $#$_ ] } @steps ],
      [
        '<perl> -S carton install --deployment --without develop',
        '<perl> Makefile.PL INSTALL_BASE=<prefix>',
        '<make> install',
        "<make> test TEST_FILES=@tests",
        '<perl> xt/bin/check-installed-driver <prefix>',
        '<perl> -S prove -lv xt/install',
      ],
      'the order of the commands';
    for my $name (qw(TEMP TMP TMPDIR)) {
        is [ map { $_->[0]{$name} } @steps ], [ ('<temporary>') x 3, ('<quoted>') x 2, '<temporary>' ],
          "the tests take a quoted temporary directory from $name";
    }
    is [ map { $_->[0]{PERL5LIB} } @steps ], [ undef, ('<modules>') x 4, undef ],
      'the archive finds no locked dependency of the checkout';
    is $steps[-1][0]{TEST_MUTATION_DISTRIBUTION}, '<archive>', 'the last command installs the received archive';
};

subtest 'every native test belongs to the Windows check' => sub {
    my @tests = Library::tests('t')->@*;
    my @native =
      grep { Test::Mutation::Source::read_bytes($_) =~ /Capability::(?:need|has)\(\s*'windows-native'/ } @tests;
    my %listed;
    for my $name ( WindowsCheck::tests() ) {
        my $pattern = quotemeta($name) =~ s{\\[*]}{[^/]*}gr;
        my @matched = grep { /\A$pattern\z/ } @tests;
        ok scalar @matched, "$name names an existing test";
        $listed{$_} = 1 for @matched;
    }
    is [ grep { !$listed{$_} } @native ], [], 'a test for Windows alone runs there';
    Gate::checked( 'native Windows tests',       scalar @native,      at_least => 6 );
    Gate::checked( 'tests of the Windows check', scalar keys %listed, at_least => 60 );
};

my $scratch = PhysicalPath::temporary();
my $project = "$scratch/project";
my $check   = Cwd::abs_path('xt/bin/check-on-windows');
my %file    = (
    'Makefile.PL' => <<'PERL',
open my $makefile, '>', 'Makefile' or die $!;
print {$makefile} "dist:\n\t\@cp source Test-Mutation-0.001.tar.gz\n";
close $makefile or die $!;
PERL
    'xt/bin/distribution-manifest' => "exit 0;\n",
    '.gitignore'                   => "/Makefile\n/Test-Mutation-*.tar.gz\n",
    source                         => "committed\n",
);
write_file( "$project/$_", $file{$_} ) for keys %file;
local $ENV{GIT_CONFIG_GLOBAL} = '/dev/null';
my @author = qw(-c user.name=Fixture -c user.email=check@example.invalid);
for my $command ( [qw(init --quiet)], [qw(add --all)], [ @author, qw(commit --quiet -m Candidate) ] ) {
    system( 'git', '-C', $project, @$command ) == 0 or die "prepare the test repository\n";
}
write_file( "$project/source", "edited\n" );
write_file( "$project/draft",  "untracked\n" );
my $remote = write_file( "$scratch/remote command", <<'SH' );
#!/bin/sh
set -eu
{
    pwd
    printf '%s\n' "$@"
    git ls-files --cached --others --exclude-standard | LC_ALL=C sort
    cat source
} > "$CHECK_LOG"
SH
chmod oct '755', $remote or die "make the remote command executable: $!";
local $ENV{CHECK_LOG} = "$scratch/log";

sub launched () {
    unlink $ENV{CHECK_LOG};
    my $program = 'cd "$1" && exec "$2" "$3" > "$4" 2>&1';
    my $status  = system 'sh', '-c', $program, 'check', $project, $^X, $check, "$scratch/output";
    my @log     = -e $ENV{CHECK_LOG} ? split /\n/, Test::Mutation::Source::read_bytes( $ENV{CHECK_LOG} ) : ();
    return ( $status >> 8, Test::Mutation::Source::read_bytes("$scratch/output"), @log );
}

subtest 'the launcher sends the candidate commit and its archive' => sub {
    local $ENV{TEST_MUTATION_WINDOWS_COMMAND} = "'$remote' machine --";
    my ( $status, $output, $directory, @log ) = launched();
    is $status, 0, 'a successful remote check passes' or diag $output;
    my $archive = 'distribution/Test-Mutation-0.001.tar.gz';
    my @native  = ( qw(perl xt/bin/check-native-windows), $archive, Digest::SHA::sha256_hex("committed\n") );
    is \@log, [ 'machine', '--', @native, sort( keys %file, $archive ), 'committed' ],
      'the remote command receives the committed files, the archive, and its digest';
    ok !-e $directory, 'the copy is removed after the check';
};

done_testing;
