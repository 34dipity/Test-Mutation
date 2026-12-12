use v5.36;
use Test2::V0;
use Encode ();
use Test::Mutation::Tree;
use Test::Mutation::Windows::LexicalPath;
use Test::Mutation::Windows::Path;

my $japanese = chr(0x6e2c) . chr(0x5b9a);
my $accented = "C:/caf" . chr(0xe9);
my $emoji    = "C:/" . chr(0x1f4d7);
for my $case ( [ 932, $japanese ], [ 1252, $accented ], [ 65001, $emoji ] ) {
    my ( $page, $name ) = @$case;
    my $bytes = Encode::encode( "cp$page", $name );
    local $INC{'Win32.pm'} = __FILE__;
    no warnings 'redefine';    ## no critic (TestingAndDebugging::ProhibitNoWarnings)
    local *Win32::GetACP = sub { return $page };
    is Test::Mutation::Windows::Path::characters($bytes), $name, "code page $page bytes become the original characters";
    is Test::Mutation::Windows::Path::wide($bytes), Encode::encode( 'UTF-16LE', "$name\0" ),
      "native bytes in code page $page identify the same Windows path";
}
{
    utf8::upgrade($emoji);
    local $INC{'Win32.pm'} = __FILE__;
    no warnings 'redefine';    ## no critic (TestingAndDebugging::ProhibitNoWarnings)
    local *Win32::GetACP = sub { die 'the Unicode name already contains characters' };
    is Test::Mutation::Windows::Path::characters($emoji), $emoji, 'an already decoded argument keeps its value';
    my $ascii = join q{}, map { chr } 0 .. 127;
    is Test::Mutation::Windows::Path::characters($ascii), $ascii, 'ASCII arguments need no native code-page lookup';
    is Test::Mutation::Windows::Path::wide($emoji), Encode::encode( 'UTF-16LE', "$emoji\0" ),
      'a Unicode scalar retains its supplementary character and receives one terminator';
}

# Windows stores a name in UTF-16, so two byte sequences that read as one name identify one file.
subtest 'both converters keep every name that a code page holds and agree on it' => sub {
    local $INC{'Win32.pm'} = __FILE__;
    no warnings 'redefine';    ## no critic (TestingAndDebugging::ProhibitNoWarnings)
    my $shown = sub ($value) { return defined $value ? $value : 'nothing' };
    for my $page ( 932, 1252, 65001 ) {
        local *Win32::GetACP = sub { return $page };
        my $cached;
        my $encoding = sub { return Test::Mutation::Windows::LexicalPath::encoding( \$cached, 0 ) };
        my $codec    = Encode::find_encoding( $encoding->() ) or die "no codec for code page $page\n";
        my @astral   = $page == 65001 ? map { chr } 0x10000, 0x1f4d7, 0x10ffff : ();
        my @broken;
        my ( $names, $sequences, $fallbacks, $unread ) = ( 0, 0, 0, 0 );
        for my $character ( ( map { chr } grep { $_ < 0xd800 || $_ > 0xdfff } 0x80 .. 0xffff ), @astral ) {
            my $rest    = $character;
            my $written = $codec->encode( $rest, Encode::FB_QUIET() );
            my $name    = "C:/$character";
            utf8::upgrade($name);
            my $code = sprintf 'U+%04X', ord $character;

            # A character outside the code page and a fallback entry both leave a name that reads back as another one.
            if ( length $rest || $codec->decode($written) ne $character ) {
                push @broken, "$code: a name that reads back as another one passes"
                  if !dies { Test::Mutation::Windows::Path::native($name) }
                  || defined Test::Mutation::Windows::LexicalPath::bytes( $name, $encoding );
                $fallbacks++;
                next;
            }
            my $native  = Test::Mutation::Windows::Path::native($name);
            my $lexical = Test::Mutation::Windows::LexicalPath::bytes( $name, $encoding );
            push @broken, "$code: the converters write different bytes" if $shown->($lexical) ne $native;
            push @broken, "$code: the name changes on its way back"
              if Test::Mutation::Windows::Path::characters($native) ne $name
              || $shown->( Test::Mutation::Windows::LexicalPath::characters( $native, $encoding ) ) ne $name;
            $names++;
        }
        my @leads  = $page == 932 ? ( 0x81 .. 0x9f, 0xe0 .. 0xfc ) : $page == 65001 ? ( 0xc2 .. 0xdf ) : ();
        my @trails = $page == 932 ? ( 0x40 .. 0x7e, 0x80 .. 0xfc ) : ( 0x80 .. 0xbf );
        my @bytes  = (
            ( map { chr } 0x80 .. 0xff ),
            map {
                my $lead = $_;
                map { chr($lead) . chr } @trails
            } @leads
        );
        for my $sequence (@bytes) {
            my $rest   = $sequence;
            my $native = "C:/$sequence";
            my $code   = unpack 'H*', $sequence;
            $codec->decode( $rest, Encode::FB_QUIET() );
            if ( length $rest ) {
                push @broken, "$code: bytes that the code page cannot read pass"
                  if !dies { Test::Mutation::Windows::Path::characters($native) }
                  || defined Test::Mutation::Windows::LexicalPath::characters( $native, $encoding );
                $unread++;
                next;
            }
            my $name = Test::Mutation::Windows::Path::characters($native);
            push @broken, "$code: the converters read different names"
              if $shown->( Test::Mutation::Windows::LexicalPath::characters( $native, $encoding ) ) ne $name;
            push @broken, "$code: the bytes written back name another file"
              if Test::Mutation::Windows::Path::characters( Test::Mutation::Windows::Path::native($name) ) ne $name;
            $sequences++;
        }
        is \@broken, [],
          "code page $page keeps $names names and $sequences byte sequences, "
          . "and refuses $fallbacks names that read back as others and $unread unreadable sequences";
        ok $fallbacks, 'the cp932 table writes some names as the bytes of others' if $page == 932;
    }
};

subtest 'a CP932 trail byte identifies its filename during separator conversion' => sub {
    local $^O = 'MSWin32';
    local $INC{'Win32.pm'} = __FILE__;
    no warnings qw(once redefine);
    local *Win32::GetACP = sub { return 932 };
    my $native   = "Q:\\\x83\x5c\\lib";
    my $expected = "Q:/\x83\x5c/lib";
    is Test::Mutation::Tree::find_root($native), $expected,
      'the filesystem receives the original multibyte name with forward separators';
    my $text = 'Q:/' . chr(0x30bd) . '/lib';
    is Test::Mutation::Windows::Path::forward_slashes($native), $text, 'display paths contain decoded characters';
    is Test::Mutation::Windows::Path::forward_slashes( 'Q:\\' . chr(0x30bd) . '\\lib' ), $text,
      'a character path retains the same filename';
};
done_testing;
