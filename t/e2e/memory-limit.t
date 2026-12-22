use v5.36;
use Test2::V0;
use lib 't/e2e/lib', 't/lib';
use PhysicalPath;
use Fixture qw(run_fixture write_file);

my $project = PhysicalPath::temporary();
write_file( "$project/lib/Steps.pm", <<'MODULE' );
package Steps;
use strict;
use warnings;

sub each_step {
    my ( $left, $step ) = @_;
    while ( $left-- ) {
        return 1 if $step->();
    }
    return 1;
}

1;
MODULE
write_file( "$project/t/steps.t", <<'TEST' );
use Test::More tests => 1;
use Steps;
my @pages;
my $page = sub { push @pages, 'x' x ( 4_194_304 + @pages ); return @pages > 100 };
ok Steps::each_step( 2, $page ), 'both steps';
TEST

subtest 'the memory limit kills a mutant that only grows' => sub {
    my $growing = sub (%limit) {
        my ($result) = run_fixture( $project, %limit );
        return [ map { $_->{status} } grep { $_->{mutant}->replacement eq '++' } $result->entries->@* ];
    };
    is $growing->(),                      ['Survived'], 'the tests pass while each page fits into memory';
    is $growing->( memory_limit => 256 ), ['Killed'],   'and fail once a process reaches the limit';
};

done_testing;
