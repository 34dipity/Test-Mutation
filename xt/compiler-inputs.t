use v5.36;
use Test2::V0;
use lib 't/lib', 'xt/lib';
use Gate;
use Library;
use Test::Mutation::Syntax::PPI;

# A source that shows a read while it loads gets no stored verdict, no comparison of its code, and no merge of its shards.
# The table names each such source of the tool with its read, and every other source keeps its compiler inputs known.
my %SHOWN = (
    'lib/Test/Mutation/CompilerInputs.pm' => 'the observer looks for an earlier record before the compilation starts',
    'lib/Test/Mutation/Shim.pm'           => 'the shim names the identity of a file when Perl runs it as a program',
);

# The sources that show a read and stand outside the table, and the entries of the table that show none.
sub violations ( $sources, $table ) {
    my %shown = map { $_ => 1 }
      grep { Test::Mutation::Syntax::PPI::shows_compile_read( $sources->{$_} ) } keys %$sources;
    return [
        ( map { "$_ shows a read while it loads" } grep { !$table->{$_} } sort keys %shown ),
        ( map { "the entry $_ shows no read" } grep { !$shown{$_} } sort keys %$table ),
    ];
}

subtest 'the gate rejects a new read at load and an entry without one' => sub {
    my %sources = (
        'lib/Plain.pm' => "package Plain;\nour \$VERSION = '0.01';\nsub size { return -s \$_[0] }\n1;\n",
        'lib/Sized.pm' => "package Sized;\nour \$SIZE = -s __FILE__;\n1;\n",
    );
    is violations( \%sources, { 'lib/Sized.pm' => 'a reason' } ), [], 'the table names the one source with a read';
    is violations( \%sources, {} ), ['lib/Sized.pm shows a read while it loads'], 'a source outside the table';
    is violations( \%sources, { 'lib/Sized.pm' => 'a reason', 'lib/Plain.pm' => 'a reason' } ),
      ['the entry lib/Plain.pm shows no read'], 'an entry that lost its read';
};

my %sources;
for my $file ( 'bin/mutation', Library::modules()->@* ) {
    open my $handle, '<:encoding(UTF-8)', $file or die "read $file: $!";
    $sources{$file} = do { local $/ = undef; readline $handle };
    close $handle or die "close $file: $!";
}
Gate::findings( 'compiler inputs', violations( \%sources, \%SHOWN ) );
Gate::checked( 'sources', scalar keys %sources, at_least => 80 );

done_testing;
