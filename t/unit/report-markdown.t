use v5.36;
use Test2::V0;
use Test::Mutation::Report::GitHub;

subtest 'a cell shows its text as written and stays one cell' => sub {
    my $loaded = eval { require Test::Mutation::Report::Markdown };
    ok $loaded, 'the library renders Markdown in one place' or return;
    is( Test::Mutation::Report::GitHub->can('_cell'), undef, 'the job summary escapes no text of its own' );
    is Test::Mutation::Report::Markdown::escaped("a|b\r\nc"), 'a&#124;b&#13;&#10;c',
      'a pipe and a line break end no cell';
    is Test::Mutation::Report::Markdown::escaped('*a* _b_ `c` [d](e) <f> &g; \h'),
      '&#42;a&#42; &#95;b&#95; &#96;c&#96; &#91;d&#93;(e) &#60;f&#62; &#38;g; &#92;h',
      'no character of the text starts markup';
    is Test::Mutation::Report::Markdown::row( [ 'lib/A.pm', 'replaced | with &', '1' ] ),
      '| lib/A.pm | replaced &#124; with &#38; | 1 |', 'a row holds one cell for each text';
};

done_testing;
