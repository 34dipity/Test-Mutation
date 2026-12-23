use v5.36;
use Test2::V0;
use lib 't/lib';

my %opened;

BEGIN {
    no warnings 'once';
    *CORE::GLOBAL::opendir = sub : prototype(*$) {
        my $path = $_[1];
        $opened{ $path =~ s{/\z}{}r }++;
        return CORE::opendir( $_[0], $path =~ /\\\z/ ? search_result($path) : $path );
    };
    delete $INC{'File/Find.pm'};
    local $SIG{__WARN__} = sub { };
    require File::Find;
}

use File::Temp ();
use Capability;
use PhysicalPath;
use Test::Mutation::Store::Key;
use Test::Mutation::Tree;
use Test::Mutation::Workspace;

Capability::need( 'posix-processes', $^O ne 'MSWin32', 'a name on Windows holds no backslash' );

=head2 search_result

Perl on Windows searches for C<NAME/*>, and for C<NAME*> when the name ends with the byte of a backslash.
A character of the Japanese code page can end with that byte.
Returns a directory with the entries that the second search finds.

=cut

sub search_result ($path) {
    my ( $parent, $start ) = $path =~ m{\A(.+)/([^/]+)\z}s;
    my $result = File::Temp::tempdir( CLEANUP => 1 );
    CORE::opendir( my $entries, $parent ) or die "read $parent: $!";
    for my $name ( grep { index( $_, $start ) == 0 } readdir $entries ) {
        mkdir "$result/$name" or die "create $result/$name: $!";
    }
    return $result;
}

sub write_file ( $path, $text ) {
    open my $out, '>:raw', $path or die "open $path: $!";
    print {$out} $text or die "write $path: $!";
    close $out         or die "close $path: $!";
    return;
}

sub project () {
    my $root = PhysicalPath::temporary();
    for my $directory (qw(lib lib/named\\)) {
        mkdir "$root/$directory" or die "create $root/$directory: $!";
        write_file( "$root/$directory/Example.pm", "package Example;\n1;\n" );
    }
    return ( $root, "$root/lib/named\\" );
}

subtest 'a walk enters a directory whose name ends with the byte of a backslash' => sub {
    my ( $root, $named ) = project();
    my $walk = sub ($start) {
        my @entries;
        Test::Mutation::Tree::find_entries( $start, sub { push @entries, $File::Find::name } );
        return [ sort @entries ];
    };
    is $walk->($root), [ $root, "$root/lib", "$root/lib/Example.pm", $named, "$named/Example.pm" ],
      'below the starting directory';
    is [ @opened{ $root, "$root/lib" } ], [ 1, 1 ], 'the walk reads each other directory once';
    {
        local $^O = 'MSWin32';
        is $walk->($named), [ $named, "$named/Example.pm" ], 'as the starting directory';
    }
    is dies { Test::Mutation::Tree::remove($named) }, undef, 'its removal starts with its files';
    ok !-e $named, 'the removal leaves nothing';
};

subtest 'the key of a tree covers such a directory' => sub {
    my ( $root, $named ) = project();
    my $before = Test::Mutation::Store::Key::tree( $root, [], 0 );
    write_file( "$named/Example.pm", "package Example;\nsub added { return 1 }\n1;\n" );
    isnt Test::Mutation::Store::Key::tree( $root, [], 0 ), $before, 'a changed file in it gives another key';
};

subtest 'a run removes an abandoned workspace from such a temporary directory' => sub {
    my ( $measured, $named ) = ( PhysicalPath::temporary(), ( project() )[1] );
    local $ENV{TMPDIR} = $named;
    my $abandoned = Test::Mutation::Workspace::acquire($measured)->directory;
    is Test::Mutation::Tree::parent($abandoned), $named, 'the workspace is in the temporary directory';
    Test::Mutation::Workspace::acquire($measured)->release(0);
    ok !-e $abandoned, 'the next run finds the workspace without a process';
};

done_testing;
