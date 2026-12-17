use v5.36;
use Test2::V0;
use Test::Mutation::Syntax::PPI;

sub shows ($source) {
    return Test::Mutation::Syntax::PPI::shows_compile_read($source) ? 1 : 0;
}

subtest 'code that names no reading builtin shows no read' => sub {
    for my $case (
        [ q{our $VERSION = '0.01'; sub f { open my $in, '<', 'x' }}, 'a version line beside a sub that opens a file' ],
        [ q{use Moo; has name => ( is => 'ro' );},                   'a call of an imported sub' ],
        [ q{BEGIN { read_table() }},                                 'a phase block that calls a sub of another file' ],
        [ q{eval $ENV{CODE};},                                       'an evaluated string' ],
        [ q{require $ENV{SETTINGS};},                                'a required file, which the compiler lists' ],
        [ q{my $value = do { 1 };},                                  'a do block' ],
        [ q{use open qw(:std);},                                     'a pragma with the name of a builtin' ],
        [ q{my %mode = ( stat => 1 );},                              'a key before a fat comma' ],
        [ q{my $mode = $table{stat};},                               'a key inside braces' ],
        [ q{my $handle = IO::File->open('x');},                      'a method with the name of a builtin' ],
        [ q{our $TEXT = "open $ENV{HOME}"; our $NAME = qr/stat/;},   'a string and a pattern that hold the name' ],
        [ q{my $limit = sub () { 3 };},                              'an empty prototype' ],
        [ q{my $trim = sub (_) { 1 };},                              'a prototype with the mark of the topic' ],
        [ q{sub f { require( glob 'x' ) }},                          'a required file inside a sub that runs later' ],
        [ q{END { stat 'x' } INIT { stat 'x' }},                     'blocks that a syntax check leaves out' ],
        [ q{has size => ( default => sub { -s $_[0]->path } );}, 'an anonymous sub, which a reference calls later' ],
        [ q{sub f { return sub { -s 'x' }->() }},                'an anonymous sub inside a sub that runs later' ],
        [ q{our $TEXT = join q{}, <DATA>;},                      'the data section, which the file itself holds' ],
      )
    {
        is shows( $case->[0] ), 0, $case->[1];
    }
};

subtest 'each builtin that reads a file or moves the directory shows a read at file scope' => sub {
    my @handle = qw(open sysopen opendir dbmopen read sysread readline readdir getc);
    for my $name ( @handle, qw(readlink stat lstat glob readpipe system exec chdir) ) {
        is shows("$name 'x';"),       1, "$name reads outside the program";
        is shows("CORE::$name 'x';"), 1, "$name reads outside the program under its full name";
    }
    is shows("die 'missing' unless -$_ 'x';"), 1, "the file test -$_ reads the filesystem"
      for qw(r w x o R W X O e z s f d l p S b c t u g k T B A M C);
    is shows($_), 1, "$_ reads outside the program"
      for q{do 'settings.pl';}, q{do $settings;}, q{my @files = <*.conf>;}, q{my $host = `hostname`;},
      q{my $host = qx{hostname};}, q{exec { $command } 'x';}, q{require( glob 'x' );};
};

subtest 'the compiler runs phase blocks, import hooks, and the arguments of an import' => sub {
    is shows("sub f { $_ { stat 'x' } }"), 1, "a $_ block inside a sub runs during compilation"
      for qw(BEGIN UNITCHECK CHECK);
    is shows("sub $_ { stat 'x' }"), 1, "Perl calls $_ while it compiles an import" for qw(import unimport A::import);
    is shows(q{sub f { use constant LIMIT => -s 'x'; }}), 1, 'the argument of a use line runs before the sub';
    is shows(q{no warnings do { stat 'x' };}),            1, 'the argument of a no line runs during compilation';
};

subtest 'code that asks for the compile mode or the deparser counts as a read' => sub {
    is shows($_), 1, "$_ can tell a comparison from a test"
      for q{our $LIMIT = $^C ? 100 : 7;}, q{use constant LIMIT => exists $INC{'B/Deparse.pm'} ? 100 : 7;},
      q{BEGIN { $LIMIT = 100 if $INC{"B/Deparse.pm"} }};
    is shows(q{sub f { return $^C || $INC{'B/Deparse.pm'} }}),    0, 'a sub that runs later';
    is shows(q{our $NAME = $INC{'Sub/Util.pm'} ? 'util' : q{};}), 0, 'a check for another module';
};

subtest 'a call through a reference can reach every sub of the file' => sub {
    is shows("my \$size = sub { -s 'x' }; $_"), 1, "$_ calls a code reference"
      for '$size->();', '&$size;', '&{$size}();', 'main->$size;', '$by_name{size}(1);', 'sub { $size->() }->();';
    is shows(q{(sub { -s 'x' })->();}),                                1, 'a statement calls its anonymous sub';
    is shows(q{sub table { -s 'x' } my $size = \&table; $size->();}),  1, 'the reference of a named sub';
    is shows(q{sub table { sub { -s 'x' } } my $size = table()->();}), 1, 'an anonymous sub inside a named one';
    is shows("my \$size = sub { -s 'x' }; $_"), 0, "$_ calls no code reference"
      for '$size = $later;', '$list->[0]{size} = 1;', 'IO::File->new;', '$later = \&$size;', '@{$list} = (1);',
      '$mask = $size & $mode;', 'sub f { $size->() }';
};

subtest 'a call of a sub in the same file shows what the sub reads' => sub {
    is shows(q{sub table { stat 'x' } BEGIN { table() }}),    1, 'a phase block calls a reading sub';
    is shows(q{sub table { stat 'x' } sub f { table() }}),    0, 'a sub that nothing calls during compilation';
    is shows(q{sub a { b() } sub b { stat 'x' } a();}),       1, 'a call reaches a reading sub through another sub';
    is shows(q{sub a { b() } sub b { a() } a();}),            0, 'two subs that call each other end the search';
    is shows(q{sub table { stat 'x' } __PACKAGE__->table;}),  1, 'a method call names the sub';
    is shows(q{sub table { stat 'x' } main::table();}),       1, 'a full name ends in the name of the sub';
    is shows(q{sub table { stat 'x' } &table;}),              1, 'a call with an ampersand names the sub';
    is shows(q{sub table { stat 'x' } my $later = \&table;}), 0, 'a reference leaves the sub for later';
    is shows(q{sub table { stat 'x' } my %h = ( table => 1 ); $h{table} = 2;}), 0, 'a key names no sub';
    is shows(q{sub table; table();}),                                           0, 'a declaration has no code';
    is shows(q{sub table ($path = glob 'x') { 1 } table();}), 1, 'a call without an argument runs its default';
    is shows(q{sub table ($path = glob 'x') { 1 }}),          0, 'the default of a sub that nothing calls';
    is shows(q{package A; sub table { 1 } package B; sub table { stat 'x' } table();}), 1,
      'a name reaches the subs of every package in the file';
};

subtest 'a read inside a string or a pattern shows as well' => sub {
    is shows($_), 1, "$_ runs its code during compilation"
      for q{our $TEXT = "@{[ stat 'x' ]}";}, q{our $TEXT = qq{${\ stat 'x' }};},
      qq{our \$TEXT = <<HERE;\n\@{[ stat 'x' ]}\nHERE\n},
      q{$name =~ m/@{[ stat 'x' ]}/;}, q{$name =~ s/a/stat 'x'/e;}, q{our $NAME = qr/(?{ stat 'x' })/;};
    is shows(q{sub f { return "@{[ stat 'x' ]}" }}),                   0, 'the string of a sub that runs later';
    is shows(q{sub table { stat 'x' } our $TEXT = "@{[ table() ]}";}), 1, 'a call inside a string names the sub';
    is shows(q{our $TEXT = "@{[ 1 + 2 ]}";}),                          0, 'a sum inside a string reads nothing';
};

subtest 'text that the parsers cannot read shows a read' => sub {
    is shows(q{sub f { return "@{[ do { BEGIN { observe() } 1 } ]}" }}), 1, 'a phase block inside a string';
    is shows(qq{our \$TEXT = "\@{[ \x0bone() ]}";}),                     1, 'code in a string that PPI refuses';
    {
        no warnings 'redefine';
        local *PPIx::Regexp::failures = sub { return 1 };
        is shows(q{our $NAME = qr/a/;}), 1, 'a pattern that its parser refuses';
    }
    no warnings 'redefine';
    local *PPI::Document::new = sub { return };
    is shows(q{1;}), 1, 'a file without a syntax tree';
};

done_testing;
