use v5.36;
use Test2::V0;
use lib 't/e2e/lib', 't/lib';
use PhysicalPath;
use Fixture qw(write_file);
use Raised;
use Test::Mutation::Settings;

subtest 'the setting memory-limit takes whole MiB from 256 on' => sub {
    my ($setting) = grep { $_->name eq 'memory-limit' } Test::Mutation::Settings::rows()->@*;
    ok $setting, 'the row of the setting' or return;
    my $directory = PhysicalPath::temporary();
    my $limit     = sub (%given) {
        return Test::Mutation::Settings::of_call( { root => $directory, %given } )->memory_limit;
    };
    my $refusal = sub ($given) {
        return Raised::message( sub { $limit->( memory_limit => $given ) } );
    };
    is $limit->(), undef, 'no limit by default';
    my $largest = 2**33;
    my @outside = ( 255, $largest + 1, 512.5 );
    is [ map { $limit->( memory_limit => $_ ) } 256, $largest ], [ 256, $largest ], 'the smallest and the largest';
    is [ map { $refusal->($_) } @outside ],
      [ map { "memory_limit takes a whole number of at least 256, not $_" } @outside ],
      'a smaller number, a number whose bytes no number of Perl holds, and a fraction';
    write_file( "$directory/mutation.toml", "memory-limit = 512\n" );
    is $limit->(), 512, 'the limit of the configuration file';
};

done_testing;
