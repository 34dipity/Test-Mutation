use v5.36;
use Test::Builder ();
use Test2::V0;
use Cwd        ();
use Encode     ();
use File::Temp ();
use lib 't/contract/lib', 't/lib';
use BoundedCommandCapture qw(capture_command);
use Samples;
use Test::Mutation;
use Test::Mutation::NativePath;

my $project = File::Temp::tempdir( CLEANUP => 1 );
my $other   = File::Temp::tempdir( CLEANUP => 1 );
my $sample  = Samples::result( statuses => ['Survived'] );

subtest 'the score assertion preserves a false-valued name and a zero threshold' => sub {
    my @seen;
    my @calls;
    no warnings 'redefine';
    local *Test::Mutation::Runner::run = sub ( $config, $listener ) {
        push @calls, [ $config->root, $config->min_score ];
        $listener->( 'resolved', { inventory => 1 } );
        return $sample;
    };
    local $ENV{TEST_MUTATION_ROOT} = $other;
    my $answer;
    my $events = Test2::API::intercept {
        $answer = mutation_score_ok( root => $project, min => 0, name => '0', on_event => sub { push @seen, [@_] } );
    };
    is $answer, 1, 'zero permits a measured score of zero';
    is \@calls, [ [ $project, 0 ] ], 'the call measures the requested project with the supplied minimum';
    is \@seen,  [ [ 'resolved', { inventory => 1 } ] ], 'the caller receives the measurement event and payload';
    my @checks = grep { $_->isa('Test2::Event::Ok') } @$events;
    is scalar @checks,   1,   'the call emits one assertion';
    is $checks[0]->name, '0', 'the provided test name is preserved';
    my $unnamed = Test2::API::intercept { $answer = mutation_score_ok( root => $project ) };
    my ($failed) = grep { $_->isa('Test2::Event::Ok') } @$unnamed;
    is $answer,       0,                                     'the default minimum refuses a score of zero';
    is $failed->name, 'the mutation score is at least 100%', 'the default test name includes the minimum';
};

subtest 'the active project is identified by its resolved path' => sub {
    symlink $project, "$other/alias" or die "link to project: $!";
    local $ENV{TEST_MUTATION_ROOT} = "$other/alias";
    no warnings 'redefine';
    local *Test::Mutation::Runner::run = sub { die "the assertion started a nested measurement\n" };
    my $answer;
    my $events = Test2::API::intercept { $answer = mutation_score_ok( root => $project ) };
    my $line   = __LINE__ - 1;
    is $answer, 1, 'the skip returns true';
    my @checks = grep { $_->isa('Test2::Event::Skip') } @$events;
    is scalar @checks,           1,                       'the alias selects the active project';
    is $checks[0]->reason,       'inside a mutation run', 'the test explains the skip';
    is $checks[0]->trace->debug, "at $0 line $line",      'and the skip names the test file';
};

# Cwd::abs_path leaves a link unresolved on Windows, where the physical path of the tree resolves it.
subtest 'the active project is identified by the physical path of the tree' => sub {
    my $alias    = "$other/junction";
    my $physical = \&Test::Mutation::Tree::physical;
    no warnings 'redefine';
    local *Test::Mutation::Tree::physical = sub ($path) { $physical->( $path eq $alias ? $project : $path ) };
    local *Test::Mutation::Runner::run    = sub { die "the assertion started a nested measurement\n" };
    local $ENV{TEST_MUTATION_ROOT}        = $alias;
    my $answer;
    my $events = Test2::API::intercept { $answer = mutation_score_ok( root => $project ) };
    is $answer, 1, 'the skip returns true';
    is [ map { $_->reason } grep { $_->isa('Test2::Event::Skip') } @$events ], ['inside a mutation run'],
      'a link that the tree resolves selects the active project';
};

subtest 'a root without a physical path is no active project' => sub {
    no warnings 'redefine';
    local *Test::Mutation::Tree::physical = sub ($path) { return };
    my @calls;
    local *Test::Mutation::Runner::run = sub ( $config, $listener ) { push @calls, $config->root; return $sample };
    local $ENV{TEST_MUTATION_ROOT} = $project;
    my $events = Test2::API::intercept { mutation_score_ok( root => $project, min => 0 ) };
    is \@calls, [$project], 'the assertion measures the project';
};

subtest 'the assertion stands at the place of its call' => sub {
    no warnings 'redefine';
    local *Test::Mutation::Runner::run = sub { return $sample };
    my $events   = Test2::API::intercept { mutation_score_ok( root => $project ) };
    my $line     = __LINE__ - 1;
    my ($failed) = grep { $_->isa('Test2::Event::Ok') } @$events;
    is $failed->trace->debug, "at $0 line $line", 'a failure names the test file';
};

subtest 'each assertion of a test file names its own line' => sub {
    my $stub = 'sub { $_[1]->( phase => {} ); return Samples::result( statuses => [q{Survived}] ) }';
    my @path = map { '-I' . Cwd::abs_path($_) } qw(lib t/contract/lib);
    my $line = sub ( $bundle, $call ) {
        open my $file, '>', "$other/score.t" or die "write a test file: $!";
        say {$file} $_
          for "use $bundle;", 'use Samples;', 'use Test::Mutation;',
          "no warnings 'redefine'; *Test::Mutation::Runner::run = $stub;", $call, 'done_testing;';
        close $file or die "close the test file: $!";
        my $run = capture_command(
            command      => [ $^X, @path, 'score.t' ],
            cwd          => $other,
            environment  => {%ENV},
            output_limit => 65536,
            timeout      => 60
        );
        return [ $run->{stderr} =~ /^# +(.* )?at (.*)[.]$/mg ];
    };
    for my $bundle (qw(Test::More Test2::V0)) {
        is $line->( $bundle, 'mutation_score_ok();' ), [ undef, 'score.t line 5' ], "a score under $bundle";
        is $line->( $bundle, 'mutation_score_ok( min => 0, on_event => sub { ok( 0, q{heard} ) } );' ),
          [ undef, 'score.t line 5' ], "and an assertion of its listener";
    }
};

subtest 'every stream shows the letters of a native name' => sub {
    my $path    = "lib/caf\xc3\xa9.pm";
    my $letters = Test::Mutation::NativePath::text($path);
    my $result  = Samples::result( statuses => ['Survived'], path => $path );
    no warnings 'redefine';
    local *Test::Mutation::Runner::run = sub { return $result };
    my $assert  = sub { return mutation_score_ok( root => $project ) };
    my $within  = sub { return Test2::API::run_subtest( 'inner', $assert, { buffered => 1 } ) };
    my $written = sub ( $layer, $call ) {
        open my $handle, ">$layer", \( my $buffer = q{} ) or die "open a buffer: $!";
        my $formatter = Test::Builder::Formatter->new( handles => [ $handle, $handle ] );
        Test2::API::intercept {
            Test2::API::test2_stack()->top->format($formatter);
            $call->();
        };
        return Encode::decode( 'UTF-8', $buffer );
    };
    for my $call ( $assert, $within ) {
        like $written->( q{},     $call ), qr/\Q$letters\E/, 'a stream of bytes gets UTF-8';
        like $written->( ':utf8', $call ), qr/\Q$letters\E/, 'a stream of characters gets characters';
    }

    my $events;
    $written->(
        q{},
        sub {
            $events = Test2::API::intercept { $assert->() }
        }
    );
    like join( q{}, map { $_->message } grep { $_->isa('Test2::Event::Diag') } @$events ), qr/\Q$letters\E/,
      'an event that never reaches the stream holds characters';
};

subtest 'the report of a TODO test has the encoding of its stream, and other events stay unchanged' => sub {
    my $path    = "lib/caf\xc3\xa9.pm";
    my $letters = Encode::encode_utf8( Test::Mutation::NativePath::text($path) );
    my $result  = Samples::result( statuses => ['Survived'], path => $path );
    no warnings 'redefine';
    local *Test::Mutation::Runner::run = sub { return $result };
    my $received = sub ( $class, $index, $layer, $call ) {
        open my $stream, ">$layer",               \( my $text   = q{} ) or die "open a buffer: $!";
        open my $other,  $layer ? '>' : '>:utf8', \( my $unused = q{} ) or die "open a buffer: $!";
        my $formatter = $class->new;
        $formatter->handles->@* = map { $_ == $index ? $stream : $other } keys $formatter->handles->@*;
        Test2::API::intercept {
            Test2::API::test2_stack()->top->format($formatter);
            $call->();
        };
        return $text;
    };
    my $assert = sub { return mutation_score_ok( root => $project ) };
    my $marked = sub ($call) { local our $TODO = 'later'; return $call->() };
    my $test   = sub { return $marked->($assert) };
    my $within = sub {
        return $marked->( sub { return Test::Builder->new->subtest( 'inner', $assert ) } );
    };
    my $block = sub {
        return todo( 'later', $assert );
    };
    for my $case ( [ 'a test', $test, 2 ], [ 'a subtest', $within, 2 ], [ 'a block', $block, 0 ] ) {
        my ( $name, $call, $index ) = @$case;
        for my $target ( [ 'Test::Builder::Formatter', $index ], [ 'Test2::Formatter::TAP', 0 ] ) {
            like $received->( @$target, q{},     $call ), qr/\Q$letters\E/, "$target->[0] writes $name in UTF-8";
            like $received->( @$target, ':utf8', $call ), qr/\Q$letters\E/, "$target->[0] encodes $name once";
        }
    }
    my $noted = sub ( $listener, $text ) {
        my $hub = Test2::API::test2_stack()->top;
        $hub->listen( sub ( $, $event, @ ) { return $listener->() if $event->summary =~ /^Scope:/ } );
        my $error = dies { $test->() };
        return Test::Builder->new->note( $text . ( $error // q{} ) );
    };
    my ($report) = grep { $_->summary =~ /^Scope:/ } Test2::API::intercept { $assert->() }->@*;
    for my $case (
        [ sub { return },           "\xe9",           qr/^\S \xe9$/m,             'a report changes no later note' ],
        [ sub { return },           $report->message, qr/^\S lib.caf\xe9[.]pm$/m, 'nor one with the same text' ],
        [ sub { ok( 1, 'heard' ) }, "\xe9",           qr/^\S \xe9$/m,             'a listener can emit an assertion' ],
        [ sub { die "stopped\n" },  "\xe9",           qr/^\S \xe9stopped$/m,      'its error changes no later note' ],
      )
    {
        my ( $listener, $text, $expected, $label ) = @$case;
        like $received->( 'Test2::Formatter::TAP', 0, q{}, sub { $noted->( $listener, $text ) } ), $expected, $label;
    }
};

done_testing;
