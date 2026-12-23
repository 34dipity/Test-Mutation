use v5.36;
use Test2::V0;
use File::Spec::Win32 ();
use Test::Mutation::NativePath;
use Test::Mutation::Windows::Path;
use Test::Mutation::Select;

subtest 'native path operations require one string argument' => sub {
    for my $name (qw(bytes bytes_or_text literal text output to_report from_report)) {
        my $convert = Test::Mutation::NativePath->can($name);
        isa_ok dies { $convert->( 'path', 'extra' ) }, ['Error::TypeTiny::WrongNumberOfParameters'],
          "$name rejects a second path argument";
        isa_ok dies { $convert->(undef) }, ['Error::TypeTiny::Assertion'], "$name rejects an undefined path";
    }
};

subtest 'POSIX native bytes preserve byte paths and UTF-8 encode characters' => sub {
    local $^O = 'linux';
    my $bytes = pack 'H*', '66ff';
    is Test::Mutation::NativePath::bytes($bytes), $bytes, 'an invalid UTF-8 octet remains a filesystem byte';

    my $accent = chr 0xe9;
    utf8::upgrade($accent);
    is unpack( 'H*', Test::Mutation::NativePath::bytes($accent) ), 'c3a9', 'a character path has fixed UTF-8 bytes';

    my $ascii = 'plain';
    utf8::upgrade($ascii);
    is unpack( 'H*', Test::Mutation::NativePath::bytes($ascii) ), '706c61696e',
      'a flagged ASCII path becomes ordinary bytes';
};

subtest 'Windows native bytes use the active ANSI code page' => sub {
    local $^O = 'MSWin32';
    local $INC{'Win32.pm'} = __FILE__;
    no warnings qw(once redefine);

    for my $case ( [ 932, 0x30bd, '835c' ], [ 1252, 0xe9, 'e9' ], [ 65001, 0x1f4d7, 'f09f9397' ] ) {
        my ( $page, $codepoint, $hex ) = @$case;
        local *Win32::GetACP = sub { return $page };
        my $characters = chr $codepoint;
        utf8::upgrade($characters);
        my $native = Test::Mutation::NativePath::bytes($characters);
        is unpack( 'H*', $native ), $hex, "code page $page has the fixed native byte oracle";
        my $literal = Test::Mutation::NativePath::literal($characters);
        is $literal, "CORE::pack(q{H*},q{$hex})", "code page $page generates a byte literal";
        my $embedded = eval $literal;    ## no critic (BuiltinFunctions::ProhibitStringyEval)
        is $@,        q{},     "the code page $page literal compiles";
        is $embedded, $native, "the code page $page literal restores the native bytes";
    }

    local *Win32::GetACP = sub { return 932 };
    my $native = pack 'H*', '835c';
    is Test::Mutation::NativePath::bytes($native), $native, 'native CP932 bytes are not transcoded';

    local *Win32::GetACP = sub { return 1252 };
    my $unrepresentable = chr 0x30bd;
    utf8::upgrade($unrepresentable);
    like dies { Test::Mutation::NativePath::bytes($unrepresentable) }, qr/does not map|represent/,
      'an unrepresentable Windows path fails instead of selecting another file';

    # The cp932 table writes these characters as the bytes of other characters.
    local *Win32::GetACP = sub { return 932 };
    for my $case (
        [ 0xe9, 'an accented letter that would lose its accent' ],
        [ 0xa5, 'a yen sign that would become a separator' ]
      )
    {
        my ( $codepoint, $name ) = @$case;
        my $path = 'C:/a' . chr $codepoint;
        utf8::upgrade($path);
        like dies { Test::Mutation::NativePath::bytes($path) }, qr/does not map/, "$name fails";
    }
    like dies { Test::Mutation::Windows::Path::characters("C:/\x81") }, qr/does not map/,
      'bytes that the code page cannot read fail instead of naming another file';
};

subtest 'the text of native bytes shows their letters' => sub {
    local $INC{'Win32.pm'} = __FILE__;
    no warnings qw(once redefine);
    for my $case (
        [ 0,     '636166c3a9',       "caf\x{e9}",           'an accented letter in UTF-8' ],
        [ 0,     'e697a5ff2ec3',     "\x{65e5}\\xFF.\\xC3", 'a name with bytes outside UTF-8' ],
        [ 0,     '5c7831425b33316d', '\x1B[31m',            'an escape in a sentence' ],
        [ 1252,  'e9',               "\x{e9}",              'an accented letter in code page 1252' ],
        [ 932,   '835c783431',       "\x{30bd}x41",         'a character that ends in the byte of a backslash' ],
        [ 932,   '6181',             'a\x81',               'an unfinished character of code page 932' ],
        [ 65001, 'f09f9397',         "\x{1f4d7}",           'a character in the UTF-8 code page' ],
      )
    {
        my ( $page, $hex, $text, $label ) = @$case;
        local $^O            = $page ? 'MSWin32' : 'linux';
        local *Win32::GetACP = sub { return $page };
        my $shown = Test::Mutation::NativePath::text( pack 'H*', $hex );
        is $shown, $text, "$label becomes text";
        local $^O = 'linux';
        is Test::Mutation::NativePath::text($shown), $text, "$label stays text on every platform";
    }
};

subtest 'one pass shows every unreadable byte' => sub {
    local $^O = 'linux';
    my ( $decode, $passes ) = ( \&Encode::decode, 0 );
    no warnings qw(prototype redefine);
    local *Encode::decode = sub { $passes++; return $decode->(@_) };
    my $shown = Test::Mutation::NativePath::text("\xff\xfe\xfd");
    is [ $shown, $passes ], [ '\xFF\xFE\xFD', 1 ], 'three bytes take a single call of the decoder';
};

subtest 'the output of a program is text line by line' => sub {
    local $INC{'Win32.pm'} = __FILE__;
    no warnings qw(once redefine);
    local *Win32::GetACP = sub { return 1252 };
    my $printed = "caf\xc3\xa9 \xe2\x9c\x93\ncaf\xe9\r\nplain";
    for my $case (
        [ linux   => "caf\x{e9} \x{2713}\ncaf\\xE9\r\nplain",  'POSIX has one encoding' ],
        [ MSWin32 => "caf\x{e9} \x{2713}\ncaf\x{e9}\r\nplain", 'Windows has UTF-8 beside its code page' ],
      )
    {
        my ( $system, $text, $label ) = @$case;
        local $^O = $system;
        is Test::Mutation::NativePath::output($printed), $text, $label;
    }
};

subtest 'a name in a report leads back to its native bytes' => sub {
    local $INC{'Win32.pm'} = __FILE__;
    no warnings qw(once redefine);
    for my $case (
        [ 0,    'caf%c3%a9',  "caf\x{e9}",   'an accented letter in UTF-8' ],
        [ 0,    'a%ff.pm',    'a\xFF.pm',    'a byte outside UTF-8' ],
        [ 0,    '%5cx41%5cx', '\x5Cx41\x',   'a backslash that would read as such a byte' ],
        [ 0,    '%5cx.t',     '\x.t',        'a short name that starts like such a byte' ],
        [ 0,    '%ff%5cxe9',  '\xFF\xe9',    'lower-case digits after such a byte' ],
        [ 1252, 'caf%e9',     "caf\x{e9}",   'an accented letter in code page 1252' ],
        [ 932,  '%83%5c.pm',  "\x{30bd}.pm", 'a character that ends in the byte of a backslash' ],
        [ 1252, 'C:%5cx64',   'C:\x64',      'a separator before a directory named x64' ],
      )
    {
        my ( $page, $escaped, $text, $label ) = @$case;
        local $^O            = $page ? 'MSWin32' : 'linux';
        local *Win32::GetACP = sub { return $page };
        my $native = $escaped =~ s/%(..)/chr hex $1/ger;
        is Test::Mutation::NativePath::to_report($native), $text, "$label becomes text";
        my $name = Test::Mutation::NativePath::from_report($text);
        is [ $name, utf8::is_utf8($name) ], [ $native, F() ], "$label returns to its bytes";
    }
    local $^O = 'linux';
    my $decoded = "caf\xe9";
    is Test::Mutation::NativePath::from_report($decoded), "caf\xc3\xa9", 'a decoder may hold a letter in one byte';
    local $^O            = 'MSWin32';
    local *Win32::GetACP = sub { return 1252 };
    my $foreign = "\x{65e5}.pm";
    is Test::Mutation::NativePath::from_report($foreign), $foreign, 'a name of another machine keeps its letters';
};

subtest 'Windows interpreter lookup decodes the command and its search path before splitting components' => sub {
    my $bytes     = pack 'H*', '835c';
    my $character = chr 0x30bd;
    my @locations;
    local $^O              = 'MSWin32';
    local @File::Spec::ISA = ('File::Spec::Win32');    ## no critic (Variables::ProtectPrivateVars)
    local $INC{'Win32.pm'} = __FILE__;
    no warnings qw(once redefine);
    local *Win32::GetACP                  = sub { return 932 };
    local *File::Spec::path               = sub { return "Q:/tools-$bytes" };
    local *Test::Mutation::Tree::absolute = sub ( $path, $root ) {
        push @locations, $path;
        return $^X;
    };
    my @interpreter = Test::Mutation::Select->can('_interpreter')->( 'Q:/project', "perl-$bytes" );
    is \@interpreter, [ $^X, 0 + $] ], 'finding the running interpreter returns its executable and Perl version';
    is \@locations, ["Q:\\tools-$character\\perl-$character.exe"],
      'the backslash byte inside either CP932 character stays inside its path component';
};

done_testing;
