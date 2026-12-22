use v5.36;
use Test2::V0;
use lib 't/contract/lib';
use Samples;
use Test::Mutation::Report::Results;

subtest 'the caveats name what limits the conclusions from a result' => sub {
    my $caveats = Test::Mutation::Report::Results->can('caveats');
    ok $caveats, 'the function exists' or return;
    my $result = Samples::result(
        statuses          => ['Survived'],
        warnings          => ['the tests share files'],
        problems          => [ { path => 'lib/B.pm', problem => 'no *.pm file' } ],
        baseline_failures => [ map { { test => $_, output => q{}, errors => q{} } } qw(t/a.t t/b.t) ],
    );
    my ($entry) = $result->entries->@*;
    my @changes =
      map { { change => $_, site => 'a site', before => $entry, after => undef } } qw(unmeasured removed unmeasured);
    is $caveats->( $result, \@changes ),
      [
        'original test failed: t/a.t',
        'original test failed: t/b.t',
        'warning: the tests share files',
        'skipped lib/B.pm: no *.pm file',
        'earlier changes not measured now: 2',
      ],
      'the failing original tests come first, and the number of unmeasured changes last';
    is $caveats->( Samples::result( statuses => ['Survived'] ) ), [], 'a complete measurement has none';
};

done_testing;
