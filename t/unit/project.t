use v5.36;
use Test2::V0;
use Encode     ();
use File::Path ();
use File::Spec ();
use File::Temp ();
use lib 't/lib';
use Capability;
use Test::Mutation::NativePath;
use Test::Mutation::Project;
use Test::Mutation::Windows::Path;

sub matches ( $pattern, $path ) {
    return scalar Test::Mutation::Project::matching( $pattern, [$path] )->@*;
}

subtest 'patterns' => sub {
    my @cases = (
        [ 'lib/**/*.pm', 'lib/A.pm',          1 ],
        [ 'lib/**/*.pm', 'lib/A/B/C.pm',      1 ],
        [ 'lib/**/*.pm', 'lib/A.pl',          0 ],
        [ 'lib/**/*.pm', 'xlib/A.pm',         0 ],
        [ 'lib/**/*.pm', 'lib/A.pm.bak',      0 ],
        [ 'lib/*.pm',    'lib/A.pm',          1 ],
        [ 'lib/*.pm',    'lib/A/B.pm',        0 ],
        [ 't/??.t',      't/01.t',            1 ],
        [ 't/??.t',      't/001.t',           0 ],
        [ '**/*.pm',     'A.pm',              1 ],
        [ '**/*.pm',     'deep/down/A.pm',    1 ],
        [ 'lib/A+B.pm',  'lib/A+B.pm',        1 ],
        [ 'lib/A+B.pm',  'lib/AAB.pm',        0 ],
        [ 'lib/**',      'lib/any/thing.txt', 1 ],
    );
    for my $case (@cases) {
        my ( $pattern, $path, $expected ) = $case->@*;
        is matches( $pattern, $path ), $expected, "$pattern against $path";
    }
};

subtest 'a pattern keeps the names of a list that it matches' => sub {
    my $matching = Test::Mutation::Project->can('matching') || sub { return [] };
    is $matching->( 'lib/*.pm', [qw(lib/B.pm t/a.t lib/A.pm)] ), [qw(lib/B.pm lib/A.pm)], 'in the order of the list';
};

subtest 'a pattern in characters selects the names that the platform writes in bytes' => sub {
    my ( $letter, $yen ) = ( "lib/Caf\x{e9}/*.pm", "lib/\x{a5}.pm" );
    utf8::upgrade($_) for $letter, $yen;
    {
        local $^O = 'linux';
        is matches( $letter, "lib/Caf\xc3\xa9/Menu.pm" ), 1, 'POSIX writes a letter in UTF-8';
    }
    {
        local $^O = 'MSWin32';
        local $INC{'Win32.pm'} = __FILE__;
        no warnings qw(once redefine);
        local *Win32::GetACP = sub { return 1252 };
        is matches( $letter, "lib/Caf\xe9/Menu.pm" ), 1, 'Windows writes a letter in its code page';
        local *Win32::GetACP = sub { return 932 };
        is matches( $yen, "lib/\xa5.pm" ), 0, 'a character that the code page writes as another one selects no name';
    }
    my $root      = File::Temp::tempdir( CLEANUP => 1 );
    my $directory = "lib/Caf\xc3\xa9";
    File::Path::make_path("$root/$directory");
    open my $handle, '>', "$root/$directory/Menu.pm" or die "open Menu.pm: $!";
    close $handle or die "close Menu.pm: $!";
    my $characters =
      $^O eq 'MSWin32'
      ? Test::Mutation::Windows::Path::characters($directory)
      : Encode::decode( 'UTF-8', $directory );
    is Test::Mutation::Project::files( $root, ["$characters/*.pm"], [] ), ["$directory/Menu.pm"],
      'the walk starts in the directory of the pattern';
};

subtest 'a question mark stands for one character of a name' => sub {
    {
        local $^O = 'linux';
        is matches( 'lib/Caf?.pm',  "lib/Caf\xc3\xa9.pm" ),  1, 'a letter of two bytes';
        is matches( 'lib/*??.pm',   "lib/\xe3\x81\x82.pm" ), 0, 'a letter of three bytes is one character';
        is matches( 'lib/Caf?.pm',  "lib/Caf\xe9.pm" ),      1, 'a byte outside UTF-8';
        is matches( 'lib/*??.pm',   "lib/\xe9.pm" ),         0, 'such a byte is one character';
        is matches( 'lib/?x41.pm',  'lib/\x41.pm' ),         1, 'a backslash';
        is matches( "lib/\xe9?.pm", "lib/\xe9\xc3\xa9.pm" ), 1, 'a pattern in bytes names them';
        is matches( 'lib/\x*.pm',   'lib/\xE9.pm' ),         1, 'a wildcard in a name that spells a byte';
        is matches( 'lib/\xE9.pm',  "lib/\xe9.pm" ),         0, 'the spelling of a byte is another name';
    }
    {
        local $^O = 'MSWin32';
        local $INC{'Win32.pm'} = __FILE__;
        no warnings qw(once redefine);
        local *Win32::GetACP = sub { return 932 };
        is matches( 'lib/?.pm', "lib/\x83\x5c.pm" ), 1, 'a letter that ends with the byte of a backslash';
    }
    my $root      = File::Temp::tempdir( CLEANUP => 1 );
    my $directory = "lib/Caf\xc3\xa9";
    File::Path::make_path("$root/$directory");
    open my $handle, '>', "$root/$directory/Menu.pm" or die "open Menu.pm: $!";
    close $handle or die "close Menu.pm: $!";
    my $marks = Test::Mutation::NativePath::text($directory) =~ s/[^\x00-\x7f]/?/gr;
    is Test::Mutation::Project::files( $root, ["$marks/*.pm"], [] ), ["$directory/Menu.pm"], 'the files of a project';
    is Test::Mutation::Project::files( $root, ['lib/**'], ["$marks/*"] ), [], 'the files that an exclusion removes';
};

subtest 'files' => sub {
    my $root = File::Spec->catdir( File::Temp::tempdir( CLEANUP => 1 ), '.project' );
    for my $path (
        'lib/A.pm',        'lib/Deep/B.pm', 'lib/Deep/notes.txt', 'lib/.hidden/C.pm',
        'local/lib/D.pm',  't/one.t',       't/sub/two.t',        't/lib/Helper.pm',
        '.git/hooks/E.pm', 'blib/lib/A.pm', 'script/tool.pl',     'lib/local/F.pm',
      )
    {
        my ($directory) = $path =~ m{\A(.*)/};
        File::Path::make_path("$root/$directory");
        open my $handle, '>', "$root/$path" or die "open $path: $!";
        close $handle or die "close $path: $!";
    }

    is Test::Mutation::Project::files( $root, ['lib/**/*.pm'], [] ), [ 'lib/A.pm', 'lib/Deep/B.pm', 'lib/local/F.pm' ],
      'sources, without hidden directories';
    is Test::Mutation::Project::files( $root, ['t/**/*.t'], [] ), [ 't/one.t', 't/sub/two.t' ], 'tests';
    is Test::Mutation::Project::files( $root, ['lib/**/*.pm'], ['lib/Deep/**'] ), [ 'lib/A.pm', 'lib/local/F.pm' ],
      'an exclude pattern';
    is Test::Mutation::Project::files( $root, [ 'lib/*.pm', 'script/*.pl', 'lib/*.pm' ], [] ),
      [ 'lib/A.pm', 'script/tool.pl' ],
      'several patterns, each file once';
    is Test::Mutation::Project::files( $root, ['**/*.pm'], [] ),
      [ 'lib/A.pm', 'lib/Deep/B.pm', 'lib/local/F.pm', 't/lib/Helper.pm' ],
      'a pattern without a directory skips vendor directories at the root';
    is Test::Mutation::Project::files( $root, ['missing/**/*.pm'], [] ), [], 'a directory that does not exist';
    is warnings { Test::Mutation::Project::files( $root, ['**/*.pm'], [] ) }, [],
      'a walk from the root raises no warning';
    is Test::Mutation::Project::files( $root, [ 'missing/**/*.pm', 'lib/*.pm' ], [] ), ['lib/A.pm'],
      'a directory that does not exist before a pattern that matches';

    if ( Capability::has( 'unprivileged', $> != 0, 'the superuser reads every directory' ) ) {
        mkdir "$root/forbidden" or die "mkdir: $!";
        chmod 0, "$root/forbidden" or die "chmod: $!";
        my @warnings = warnings { Test::Mutation::Project::files( $root, ['lib/**/*.pm'], [] ) }->@*;
        my @walked   = warnings { Test::Mutation::Project::files( $root, ['**/*.pm'],     [] ) }->@*;
        chmod 0700, "$root/forbidden" or die "chmod: $!";
        is \@warnings, [], 'a pattern under one directory reads no other directory';
        ok scalar(@walked), 'and a walk from the root does try the unreadable directory';
    }
};

subtest 'file discovery uses one resolved root for the whole walk' => sub {
    my $root = File::Temp::tempdir( CLEANUP => 1 );
    File::Path::make_path("$root/lib");
    open my $handle, '>', "$root/lib/Resolved.pm" or die "open Resolved.pm: $!";
    close $handle or die "close Resolved.pm: $!";
    my $requested = "$root/missing-request";
    my @resolved;

    no warnings qw(redefine);    ## no critic (TestingAndDebugging::ProhibitNoWarnings)
    local *Test::Mutation::Tree::find_root = sub ($path) {
        push @resolved, $path;
        return $root;
    };

    is Test::Mutation::Project::files( $requested, ['lib/*.pm'], [] ), ['lib/Resolved.pm'],
      'the resolved root supplies existence checks, traversal, and relative names';
    is \@resolved, [$requested], 'the requested root is resolved once';
};

subtest 'the default script set follows the selected interpreter' => sub {
    my $root    = File::Temp::tempdir( CLEANUP => 1 );
    my @scripts = (
        [ 'direct',          "#!/usr/local/bin/perl5.38 -w\nexit;\n",                         1 ],
        [ 'portable',        "#!/usr/bin/env -S perl -w\nexit;\n",                            1 ],
        [ 'plain.pl',        "print 7;\n",                                                    1 ],
        [ 'utf8.pl',         "\xEF\xBB\xBF#!/usr/bin/perl\nprint 7;\n",                       1 ],
        [ 'marked-command',  "\xEF\xBB\xBF#!perl -w\nprint 7;\n",                             1 ],
        [ 'marked-shell.pl', "\xEF\xBB\xBF#!/bin/sh\nexit 0\n",                               0 ],
        [ 'binary.pl',       "\x00" . ( 'x' x 8192 ),                                         0 ],
        [ 'shell.pl',        "#!/bin/sh\n# a perl program follows some other time\nexit 0\n", 0 ],
        [ 'preamble.pl',     "#!/bin/sh\nexec perl -x \"\$0\"\n#!perl\nprint 7;\n",           1 ],
        [ 'readme',          "useful example:\n#!perl\nprint 7;\n",                           0 ],
        [ 'ambiguous',       "#!/opt/perl-helper/bin/sh\n",                                   0 ],
        [ 'windows',         "#!C:\\strawberry\\perl\\bin\\perl.exe -w\r\nexit;\r\n",         1 ],
        [ 'windows-shell',   "#!C:\\perl\\bin\\sh.exe\r\nexit 0\r\n",                         0 ],
        [ 'windows-helper',  "#!C:\\tools\\perl.execute\r\n",                                 0 ],
    );
    for my $script (@scripts) {
        my ( $file, $bytes, $expected ) = @$script;
        open my $out, '>:raw', "$root/$file" or die "open $file: $!";
        print {$out} $bytes;
        close $out or die "close $file: $!";
        is Test::Mutation::Project::perl_script("$root/$file"), $expected, $file;
    }
    like dies { Test::Mutation::Project::perl_script( [] ) }, qr/type constraint "Str"/,
      'script detection checks the supplied path';
    is Test::Mutation::Project::perl_script($root), 0, 'directories cannot be commands';
};

subtest 'default_jobs leaves one processor free' => sub {
    is [ map { Test::Mutation::Project::default_jobs($_) } 1, 2, 3, 8 ], [ 1, 1, 2, 7 ],
      'one less, and never below one';
};

done_testing;
