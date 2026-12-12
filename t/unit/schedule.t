use v5.36;
use Test2::V0;
use Cwd ();
use Test::Mutation::Schedule;

my @tests    = qw(t/a.t t/b.t);
my $parallel = { par => [ { seq => 't/a.t' }, 't/b.t' ] };
my $serial   = { seq => [ { par => ['t/a.t'] }, 't/b.t' ] };
ok Test::Mutation::Schedule::compatible( $parallel, @tests ), 'different parallel branches may overlap';
ok !Test::Mutation::Schedule::compatible( $serial,  @tests ), 'successive serial branches wait';
ok Test::Mutation::Schedule::queue( undef, \@tests )->get_job, 'the default scheduler accepts an absent rule';
my $cycle = { seq => [] };
push $cycle->{seq}->@*, $cycle;

for my $rule (
    {},
    { all => 't/*.t' },
    { seq => [], par => [] },
    { par => undef },
    { seq => [ { par => {} } ] },
    { par => [undef] }, $cycle
  )
{
    local $SIG{ALRM} = sub { die "the scheduler did not reject the rule\n" };
    alarm 1;
    my $error = dies { Test::Mutation::Schedule::compatible( $rule, @tests ) };
    alarm 0;
    like $error, qr/type constraint/, 'invalid rules fail at the boundary';
}
pop $cycle->{seq}->@*;

# The harness places each test at the first pattern that names it, and the tests that no pattern names run last in sequence.
# Two tests overlap exactly when the innermost clause that holds both is parallel.
subtest 'two tests overlap in either order exactly when their innermost common clause is parallel' => sub {
    my @names = qw(t/a.t t/b.t t/c.t);
    my %named = (
        't/a.t'     => ['t/a.t'],
        't/b.t'     => ['t/b.t'],
        't/*.t'     => \@names,
        't/{a,c}.t' => [qw(t/a.t t/c.t)],
        'x/*.t'     => [],
    );
    my @patterns = sort keys %named;
    my @inner;
    for my $mode (qw(par seq)) {
        push @inner, map { +{ $mode => $_ } } @patterns;
        for my $first (@patterns) {
            push @inner, map { +{ $mode => [ $first, $_ ] } } @patterns;
        }
    }
    my @rules = @inner;
    for my $mode (qw(par seq)) {
        for my $first ( @patterns, @inner ) {
            push @rules, map { +{ $mode => [ $first, $_ ] } } @patterns, @inner;
        }
    }
    my $places = sub ( $rule, @chosen ) {
        my @pool = keys @chosen;
        my @place;
        my $walk;
        $walk = sub ( $clause, @path ) {
            my ($mode) = keys %$clause;
            my $child = 0;
            for my $item ( ref $clause->{$mode} ? $clause->{$mode}->@* : $clause->{$mode} ) {
                if ( ref $item ) {
                    $walk->( $item, @path, $mode, $child++ );
                    next;
                }
                my %match = map { $_ => 1 } $named{$item}->@*;
                $place[$_] = [ @path, $mode, $child++ ] for grep { $match{ $chosen[$_] } } @pool;
                @pool = grep { !$match{ $chosen[$_] } } @pool;
            }
        };
        $walk->( $rule, 'seq', 0 );
        my $last = 0;
        $place[$_] = [ 'seq', ++$last ] for @pool;
        return @place;
    };
    my $overlap = sub ( $one, $other ) {
        my $step = 0;
        $step += 2 while $one->[ $step + 1 ] == $other->[ $step + 1 ];
        return $one->[$step] eq 'par' ? 1 : 0;
    };
    my $text;
    $text = sub ($clause) {
        return $clause if !ref $clause;
        my ($mode) = keys %$clause;
        return
          "$mode("
          . join( q{ }, map { $text->($_) } ref $clause->{$mode} ? $clause->{$mode}->@* : $clause->{$mode} ) . ')';
    };
    my ( @wrong, $pairs, $overlapping );
    for my $rule (@rules) {
        for my $running (@names) {
            for my $candidate (@names) {
                $pairs++;
                my $expected = $overlap->( $places->( $rule, $running, $candidate ) );
                my $actual   = Test::Mutation::Schedule::compatible( $rule, $running, $candidate ) ? 1 : 0;
                $overlapping += $expected;
                push @wrong, join q{ }, $text->($rule), $running, $candidate, "gives $actual" if $actual != $expected;
            }
        }
    }
    is scalar @wrong, 0, "the harness agrees with the rule on $pairs ordered pairs under " . @rules . ' rules'
      or diag join "\n", @wrong[ 0 .. ( $#wrong < 4 ? $#wrong : 4 ) ];
    ok $overlapping > 0 && $overlapping < $pairs, "$overlapping of the pairs may overlap and the others wait";
};

subtest 'the distribution checks its smallest observable contracts before nested measurements' => sub {
    delete local $ENV{HARNESS_RULESFILE};
    my $rules = Test::Mutation::Schedule::rules( Cwd::getcwd() );
    my @input = qw(t/e2e/work.t t/contract/reasons.t xt/example.t t/shim/trace.t
      t/unit/runner-work.t t/discovery/oracles.t t/assumptions/tools.t);
    my @ordered = map { $_->filename } Test::Mutation::Schedule::queue( $rules, \@input )->get_all;
    is \@ordered, [ @input[ 4, 3, 6, 1, 5, 0, 2 ] ], 'every selected path runs in its declared group';
    ok Test::Mutation::Schedule::compatible( $rules, @input[ 0, 4 ] ),
      'compiling and running independent tests in different groups can overlap';
    ok Test::Mutation::Schedule::compatible( $rules, $input[0], $input[0] ),
      'the project imposes no serial lock on independent mutant copies';
};

done_testing;
