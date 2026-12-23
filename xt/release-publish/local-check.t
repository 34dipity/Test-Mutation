use v5.36;
use Test2::V0;
use File::Copy qw(copy);
use File::Path qw(make_path);
use File::Temp ();
use JSON::PP   ();
use YAML::PP   ();
use lib 't/lib', 't/e2e/lib';
use Fixture qw(write_file);
use Gate;
use Test::Mutation::Source ();

my $dir    = File::Temp::tempdir( CLEANUP => 1 );
my $repo   = 'P4suta/Test-Mutation';
my $owner  = 42543015;
my $source = 'ab' x 20;
my $head   = 'cd' x 20;
my $tree   = 'ef' x 20;
my $pass   = { context => 'release/local', state => 'success', creator => { id => $owner } };
my $json   = JSON::PP->new;

write_file( "$dir/gh", <<'PERL' );
#!/usr/bin/env perl
use strict;
use warnings;
use JSON::PP ();
my $path = pop @ARGV;
my $pages = $path =~ m{/statuses[?]per_page=100\z} ? 1 : 0;
die "unexpected gh arguments: @ARGV" unless "@ARGV" eq ( $pages ? 'api --paginate --slurp' : 'api' );
my $responses = JSON::PP::decode_json( $ENV{CHECK_RESPONSES} );
($path) = grep { m{/pulls[?]} } keys %$responses if $path =~ m{/pulls[?]per_page=100\z} && !exists $responses->{$path};
die "unexpected API request: $path" unless exists $responses->{$path};
print JSON::PP::encode_json( $responses->{$path} );
exit( $path eq ( $ENV{FAILED_REQUEST} || q{} ) ? 1 : 0 );
PERL
chmod oct('755'), "$dir/gh" or die "chmod gh: $!";

sub statuses ($sha) { return "repos/$repo/commits/$sha/statuses?per_page=100" }
sub commit   ($sha) { return "repos/$repo/git/commits/$sha" }
my $proposals = "repos/$repo/pulls?state=closed&base=main&head=P4suta:release-please--branches--main"
  . '&sort=updated&direction=desc&per_page=100';

sub admits ( $responses, %env ) {
    local %ENV = (
        %ENV,
        PATH                => "$dir:$ENV{PATH}",
        CONTROLLER          => q{.},
        SOURCE_SHA          => $source,
        GITHUB_SHA          => $source,
        GITHUB_REPOSITORY   => $repo,
        GITHUB_EVENT_NAME   => 'workflow_dispatch',
        REPOSITORY_OWNER_ID => $owner,
        CHECK_RESPONSES     => $json->encode($responses),
        %env
    );
    return system( 'bash', "$ENV{CONTROLLER}/xt/bin/verify-local-release-check" ) == 0;
}

subtest 'the candidate rejects stale or unauthorized release statuses' => sub {
    my $endpoint = statuses($source);
    my $other    = { %$pass, context => 'other', state => 'failure' };
    ok admits( { $endpoint => [ [$other], [$pass] ] } ), 'a successful status on a later page approves the candidate';
    my @updates =
      ( { %$pass, state => 'failure' }, { %$pass, state => 'pending' }, { %$pass, creator => { id => $owner + 1 } }, );
    for my $update (@updates) {
        ok !admits( { $endpoint => [ [ $update, $pass ] ] } ), 'an older success cannot replace the latest status';
    }
    Gate::checked( 'superseding status updates', scalar @updates, at_least => 3 );
    ok !admits( { $endpoint => [ [$other] ] } ), 'a manual rehearsal requires the selected commit to pass';
    ok !admits( { $endpoint => [ [$pass] ] }, FAILED_REQUEST => $endpoint ),
      'an API failure invalidates even a partial success response';
};

my $proposal = {
    number           => 66,
    state            => 'closed',
    merged_at        => '2026-12-23T01:02:03Z',
    merge_commit_sha => $source,
    user             => { type => 'Bot', id => 297731343 },
    head             => { repo => { full_name => $repo }, ref => 'release-please--branches--main', sha => $head },
    base             => { repo => { full_name => $repo }, ref => 'main' },
};

sub proposal_among ( $pulls, %env ) {
    local %ENV = (
        %ENV,
        PATH              => "$dir:$ENV{PATH}",
        SOURCE_SHA        => $source,
        GITHUB_REPOSITORY => $repo,
        CHECK_RESPONSES   => $json->encode( { $proposals => $pulls } ),
        %env
    );
    my $found = qx{bash xt/bin/find-release-proposal};
    return $? ? 'failed' : $found;
}

subtest 'the lookup of a commit rejects every pull request except its merged release proposal' => sub {
    my @changes = (
        [ 'merge time'  => { merged_at        => undef } ],
        [ state         => { state            => 'open' } ],
        [ commit        => { merge_commit_sha => $head } ],
        [ 'bot type'    => { user             => { type => 'User', id => 297731343 } } ],
        [ bot           => { user             => { type => 'Bot',  id => 1 } } ],
        [ destination   => { base => { $proposal->{base}->%*, repo => { full_name => 'fork/Test-Mutation' } } } ],
        [ base          => { base => { $proposal->{base}->%*, ref  => 'other' } } ],
        [ fork          => { head => { $proposal->{head}->%*, repo => { full_name => 'fork/Test-Mutation' } } } ],
        [ 'lost fork'   => { head => { $proposal->{head}->%*, repo => undef } } ],
        [ branch        => { head => { $proposal->{head}->%*, ref  => 'ordinary' } } ],
        [ 'head commit' => { head => { $proposal->{head}->%*, sha  => 'main' } } ],
    );
    my @others = map { +{ %$proposal, $_->[1]->%* } } @changes;
    is proposal_among( [ @others, $proposal ] ), "66 $head\n", 'the lookup prints the number and the head commit';
    is proposal_among( [ $others[$_] ] ), "none\n", "a different $changes[$_][0] identifies no proposal"
      for keys @changes;
    Gate::checked( 'altered proposals', scalar @others, at_least => 11 );
    is proposal_among( [] ),                                        "none\n", 'a commit can have no pull request';
    is proposal_among( [ $proposal, $proposal ] ),                  "none\n", 'two matches identify no proposal';
    is proposal_among( { message => 'Not Found' } ),                'failed', 'an unexpected response fails the lookup';
    is proposal_among( [$proposal], FAILED_REQUEST => $proposals ), 'failed', 'a failed request fails the lookup';
};

subtest 'the lookup finds a merged proposal before GitHub associates its commit' => sub {
    my $responses = { "repos/$repo/commits/$source/pulls?per_page=100" => [], $proposals => [$proposal] };
    is proposal_among( [], CHECK_RESPONSES => $json->encode($responses) ), "66 $head\n",
      'the list of closed release proposals holds the merge commit';
};

my %push    = ( GITHUB_EVENT_NAME => 'push' );
my %answers = (
    statuses($source) => [ [] ],
    statuses($head)   => [ [$pass] ],
    $proposals        => [$proposal],
    commit($source)   => { sha => $source, tree => { sha => $tree } },
    commit($head)     => { sha => $head,   tree => { sha => $tree } },
);

subtest 'a merged release proposal can carry approval only across identical Git trees' => sub {
    ok admits( \%answers, %push ), 'GitHub reports the same tree on the approved proposal and its merge';
    ok !admits( \%answers ),       'a dispatch cannot reuse the approval of a proposal';
    ok !admits( \%answers, %push, GITHUB_SHA => $head ), 'another pushed commit cannot approve the candidate';
    ok !admits( { %answers, $proposals => [] }, %push ),
      'a commit without a merged release proposal needs its own status';
    for my $wrong (
        { sha => $source, tree => { sha => $tree } },
        { sha => $head,   tree => { sha => 'a' x 40 } },
        { sha => $head,   tree => {} },
      )
    {
        ok !admits( { %answers, commit($head) => $wrong }, %push ), 'an unrelated commit or tree cannot reuse approval';
    }
    my $failure = { %$pass, state => 'failure' };
    ok !admits( { %answers, statuses($source) => [ [$failure] ] }, %push ),
      'a candidate failure overrides a successful proposal';
    ok !admits( { %answers, statuses($head) => [ [] ] }, %push ), 'an untested proposal cannot approve a merge';
    ok !admits( \%answers, %push, FAILED_REQUEST => $_ ), 'a failed request fails verification'
      for $proposals, commit($head);
};

subtest 'a push changes the release version only by merging its proposal' => sub {
    my $workflow = YAML::PP->new( schema => ['Failsafe'] )->load_file('.github/workflows/release-please.yml');
    my @steps    = $workflow->{jobs}{proposal}{steps}->@*;
    my ($find)   = grep { ( $_->{id} || q{} ) eq 'find' } @steps;
    my $checkout = File::Temp::tempdir( CLEANUP => 1 );
    my @git      = ( 'git', '-C', $checkout, qw(-c core.hooksPath=/dev/null -c commit.gpgsign=false) );
    push @git, qw(-c user.name=Fixture -c user.email=check@example.invalid);
    make_path("$checkout/xt/bin");
    copy( 'xt/bin/find-release-proposal', "$checkout/xt/bin" ) or die "copy the lookup: $!";
    system( @git, 'init', '-q' ) == 0                          or die 'create the repository';
    my $change = sub ( $file, $text ) {
        write_file( "$checkout/$file", $text );
        system( @git, 'add', q{.} ) == 0 or die "stage $file";
        system( @git, 'commit', '-qm', "Change $file" ) == 0 or die "commit $file";
    };
    my $found = sub ( $pulls, $before = 'HEAD^' ) {
        my $output = "$dir/output";
        write_file( $output, q{} );
        local %ENV = (
            %ENV,
            PATH              => "$dir:$ENV{PATH}",
            CHECKOUT          => $checkout,
            BEFORE_SHA        => $before,
            SOURCE_SHA        => $source,
            GITHUB_REPOSITORY => $repo,
            GITHUB_OUTPUT     => $output,
            CHECK_RESPONSES   => $json->encode( { $proposals => $pulls } ),
        );
        return 'failed' if system 'bash', '-e', '-c', qq{cd "\$CHECKOUT"\n$find->{run}};
        return Test::Mutation::Source::read_bytes($output);
    };
    $change->( '.release-please-manifest.json', '{".":"0.0.0"}' );
    $change->( 'README.md',                     'ordinary' );
    is $found->( [] ), q{}, 'an ordinary commit names no proposal';
    $change->( '.release-please-manifest.json', qq({\n  ".": "0.0.0"\n}\n) );
    is $found->( [] ), q{}, 'a reformatted manifest keeps the release version';
    $change->( '.release-please-manifest.json', '{".":"0.1.0"}' );
    is $found->( [$proposal] ), "number=66\n", 'a merged proposal passes its number to the release jobs';
    is $found->( [] ),          'failed',      'a changed version without its proposal stops the run';
    $change->( 'README.md', 'later' );
    is $found->( [], 'HEAD^^' ),       'failed', 'a later commit of the same push hides no changed version';
    is $steps[0]{with}{'fetch-depth'}, '0',      'the checkout reaches the commit before the push';
};

subtest 'the identity job checks out every script that its verifier runs' => sub {
    my $gate       = YAML::PP->new( schema => ['Failsafe'] )->load_file('.github/workflows/release-gate.yml');
    my ($checkout) = grep { ( $_->{with}{path} || q{} ) eq 'controller' } $gate->{jobs}{candidate}{steps}->@*;
    my $controller = File::Temp::tempdir( CLEANUP => 1 );
    make_path("$controller/xt/bin");
    copy( $_, "$controller/$_" ) or die "copy $_: $!" for split /\n/, $checkout->{with}{'sparse-checkout'};
    ok admits( \%answers, %push, CONTROLLER => $controller ), 'the sparse checkout approves a merged proposal';
};

done_testing;
