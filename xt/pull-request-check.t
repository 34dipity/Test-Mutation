use v5.36;
use Test2::V0;
use YAML::PP ();
use lib 't/lib', 'xt/lib';
use Gate;
use TaskGraph ();

sub hosted () {
    return YAML::PP->new( schema => ['Failsafe'] )->load_file('.github/workflows/check.yml');
}

my %starts = map { $_ => 1 } qw(merge_group pull_request workflow_call);

sub violations ($hosted) {
    my @names = sort keys $hosted->{jobs}->%*;
    my @found = map { "starts on $_" } grep { !$starts{$_} } sort keys $hosted->{on}->%*;
    push @found, 'holds the jobs ' . join q{, }, @names if @names != 1;
    for my $name (@names) {
        my ( $image, $limit, $matrix ) = $hosted->{jobs}{$name}->@{qw(runs-on timeout-minutes strategy)};
        push @found, "runs $name on $image"              if $image ne 'ubuntu-24.04';
        push @found, "runs $name longer than 10 minutes" if !defined $limit || $limit > 10;
        push @found, "repeats $name in a matrix"         if defined $matrix;
    }
    return \@found;
}

subtest 'the rules reject a check that is no single short job' => sub {
    my $refused = sub ($change) {
        my $hosted = hosted();
        $change->( $hosted, $hosted->{jobs}{check} );
        return violations($hosted);
    };
    is $refused->( sub ( $hosted, $job ) { $hosted->{on}{schedule} = {} } ), ['starts on schedule'], 'another trigger';
    is $refused->( sub ( $hosted, $job ) { $hosted->{jobs}{proofs} = $job } ), ['holds the jobs check, proofs'],
      'a second job';
    is $refused->( sub ( $hosted, $job ) { $job->{'runs-on'} = 'ubuntu-latest' } ), ['runs check on ubuntu-latest'],
      'an image that moves';
    is $refused->( sub ( $hosted, $job ) { $job->{'timeout-minutes'} = 11 } ), ['runs check longer than 10 minutes'],
      'a longer limit';
    is $refused->( sub ( $hosted, $job ) { delete $job->{'timeout-minutes'} } ), ['runs check longer than 10 minutes'],
      'the limit of GitHub';
    is $refused->( sub ( $hosted, $job ) { $job->{strategy} = {} } ), ['repeats check in a matrix'], 'a matrix';
};

my $workflow = hosted();
my @jobs     = values $workflow->{jobs}->%*;

subtest 'GitHub checks a pull request in one short job' => sub {
    is [ sort keys $workflow->{on}->%* ], [ sort keys %starts ],
      'a pull request, the merge queue, and a release start the job';
    Gate::findings( 'pull-request-check', violations($workflow) );
    Gate::checked( 'steps of the hosted job', scalar $jobs[0]{steps}->@*, at_least => 6 );
};

my @steps = $jobs[0]{steps}->@*;

subtest 'the job runs the tests of an installation and two audits' => sub {
    my @tasks = grep { ( $_->{run} // q{} ) =~ /\Amise / } @steps;
    is [ map { $_->{run} } @tasks ], [ 'mise run setup', 'mise run check-hosted' ], 'one task holds the checks';
    my $task = TaskGraph::tasks()->{'check-hosted'};
    is $task->{depends}, [qw(audit secrets)], 'the task audits the dependencies and scans for secrets';
    is $task->{run}, 'sh xt/bin/run-in-quoted-temporary-directory prove -lr -j4 t/unit t/shim t/assumptions',
      'the tests fill the four processors of the runner';
    is $tasks[-1]{env}{TEST_MUTATION_REQUIRE}, 'git,class,processor-count,unprivileged,toolchain,linux-subreaper',
      'a test that lacks one of these capabilities fails the job';
};

subtest 'a release reads no cache that a pull request wrote' => sub {
    my ($mise)    = grep { ( $_->{uses} // q{} ) =~ m{\Ajdx/mise-action@} } @steps;
    my ($modules) = grep { ( $_->{uses} // q{} ) =~ m{\Aactions/cache@} } @steps;
    is $mise->{with}{cache},   q[${{ inputs.ref == '' }}], 'a release installs its tools afresh';
    is $modules->{if},         q[${{ inputs.ref == '' }}], 'a release installs its modules afresh';
    is $modules->{with}{path}, 'local',                    'the cache holds the installed modules';
    is $modules->{with}{key},
      q[modules-${{ runner.arch }}-${{ hashFiles('cpanfile.snapshot', 'mise.toml', '.github/workflows/check.yml') }}],
      'the lockfile, the tools, and the job name the cache';
    is $modules->{with}{'restore-keys'}, undef, 'no other lockfile supplies the modules';
};

subtest 'a release names the commit that the job checks' => sub {
    my $ref = $workflow->{on}{workflow_call}{inputs}{ref};
    is [ $ref->@{qw(type required)} ], [qw(string true)], 'the caller passes the commit';
    is $workflow->{concurrency},
      { group => 'check-${{ inputs.ref || github.ref }}', 'cancel-in-progress' => 'true' },
      'another commit cancels no check of a release';
    my ($checkout) = grep { ( $_->{uses} // q{} ) =~ m{\Aactions/checkout@} } @steps;
    is $checkout->{with}, { ref => '${{ inputs.ref }}', 'persist-credentials' => 'false' },
      'the job checks the named commit and keeps no credentials';
    is $workflow->{permissions}, { contents => 'read' }, 'the job only reads the repository';
};

done_testing;
