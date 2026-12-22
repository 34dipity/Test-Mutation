use v5.36;
use Test2::V0;
use lib 't/e2e/lib', 't/lib';
use PhysicalPath;
use Fixture qw(write_file);
use Raised;
use Test::Mutation::Launch;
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

subtest 'the command of a process with a limit in KiB' => sub {
    my $root   = PhysicalPath::temporary();
    my $launch = sub ( $system, %limit ) {
        local $^O = $system;
        return Test::Mutation::Launch::test_command(
            perl    => $^X,
            root    => $root,
            program => 't/check.t',
            tmp     => $root,
            lib     => ['a library'],
            switch  => ['-w'],
            env     => {},
            %limit,
        );
    };
    my $plain   = $launch->($^O);
    my @systems = qw(linux darwin MSWin32);
    my $limited = eval {
        return { map { $_ => $launch->( $_, memory => 524_288 ) } @systems };
    };
    ok defined $limited, 'a limit' or return;
    my @shell = ( '/bin/sh', '-c', 'ulimit -S -v "$1" && shift && exec "$@"', 'sh', 524_288 );
    my $posix = { $plain->%*, command => [ @shell, $plain->{command}->@* ] };
    is $limited, { linux => $posix, darwin => $posix, MSWin32 => { $plain->%*, memory => 524_288 } },
      'a shell sets the limit before Perl starts, and the pool sets it on Windows';
    is [ map { $launch->( $_, memory => undef ) } @systems ], [ ($plain) x 3 ], 'no limit leaves the command alone';
};

done_testing;
