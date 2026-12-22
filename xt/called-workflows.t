use v5.36;
use Test2::V0;
use File::Glob ();
use File::Temp ();
use YAML::PP   ();
use lib 't/lib', 't/e2e/lib';
use Fixture qw(write_file);
use Gate;
use Test::Mutation::Source ();

my %RANK = ( none => 0, read => 1, write => 2 );

sub workflows ($directory) {
    my %workflow;
    for my $path ( File::Glob::bsd_glob("$directory/*.yml") ) {
        my $text   = Test::Mutation::Source::read_bytes($path);
        my ($name) = $path =~ m{([^/]+)\z};
        my %secret = map { $_ => 1 } $text =~ /\bsecrets[.](\w+)/g;
        $workflow{$name} = YAML::PP->new( schema => ['Failsafe'] )->load_string($text);
        $workflow{$name}{reads} = [ sort keys %secret ];
    }
    return \%workflow;
}

sub calls ($workflows) {
    my @calls;
    for my $name ( sort keys %$workflows ) {
        my $jobs = $workflows->{$name}{jobs};
        for my $id ( sort keys %$jobs ) {
            next unless ( $jobs->{$id}{uses} // q{} ) =~ m{\A[.]/[.]github/workflows/([^/]+)\z};
            my $granted = $jobs->{$id}{permissions} // $workflows->{$name}{permissions};
            push @calls,
              { caller => "$name $id", called => $1, granted => $granted, passed => $jobs->{$id}{secrets} // {} };
        }
    }
    return @calls;
}

sub refusals ($workflows) {
    my @refusals;
    for my $call ( calls($workflows) ) {
        my $called   = $workflows->{ $call->{called} };
        my $trigger  = $called->{on}{workflow_call};
        my $declared = ref $trigger ? $trigger->{secrets} // {} : {};
        for my $secret ( $called->{reads}->@* ) {
            push @refusals, "$call->{called} does not require $secret"
              if ( $declared->{$secret}{required} // q{} ) ne 'true';
            push @refusals, "$call->{caller} passes no $secret" unless exists $call->{passed}{$secret};
        }
        for my $id ( sort keys $called->{jobs}->%* ) {
            my $requested = $called->{jobs}{$id}{permissions} // $called->{permissions};
            push @refusals, map { "$call->{caller} grants no $_: $requested->{$_} to $id" }
              grep { $RANK{ $requested->{$_} } > $RANK{ $call->{granted}{$_} // 'none' } } sort keys %$requested;
        }
    }
    return \@refusals;
}

subtest 'every caller of a local workflow grants its permissions and passes its secrets' => sub {
    my $scratch = File::Temp::tempdir( CLEANUP => 1 );
    write_file( "$scratch/called.yml", <<'YAML' );
on:
  workflow_call:
permissions:
  contents: read
jobs:
  build:
    steps: []
  publish:
    permissions:
      contents: write
    steps:
      - run: publish
        env:
          TOKEN: ${{ secrets.TOKEN }}
YAML
    write_file( "$scratch/caller.yml", <<'YAML' );
permissions:
  contents: read
jobs:
  release:
    uses: ./.github/workflows/called.yml
YAML
    is refusals( workflows($scratch) ),
      [
        'called.yml does not require TOKEN',
        'caller.yml release passes no TOKEN',
        'caller.yml release grants no contents: write to publish',
      ],
      'GitHub would refuse the call or leave the secret empty';

    my $workflows = workflows('.github/workflows');
    Gate::checked( 'calls of local workflows', scalar( () = calls($workflows) ), at_least => 4 );
    is refusals($workflows), [], 'every call in this repository receives what it needs';
};

done_testing;
