use v5.36;
use Test2::V0;
use lib 't/contract/lib', 't/e2e/lib', 't/lib';
use Fixture qw(copy_of write_file);
use World;

subtest 'the list ends with its count and with what has no mutant' => sub {
    my $root = copy_of('calc');
    write_file( "$root/lib/Twice.pm", "package Twice;\nsub one { return 1 if !!\$_[0] }\n1;\n" );
    write_file( "$root/lib/Odd.pm",   "package Odd;\rsub one { return 1 }\n1;\n" );
    my $ending = sub (@operands) {
        my $listed = World::observe( [ 'list', @operands ], cwd => $root );
        is [ $listed->@{qw(exit stderr)} ], [ 0, q{} ], 'the list succeeds';
        return [ grep { !/\A[0-9a-f]{12}  / } split /\n/, $listed->{stdout} ];
    };
    is $ending->('lib/Calc.pm'), ['21 mutants'], 'a file with a mutant for every change';
    is $ending->( 'lib/Twice.pm', 'lib/Odd.pm' ),
      [
        '4 mutants',
        '1 change not made:',
        '  1  another change leaves the same text',
        'skipped lib/Odd.pm: the file has a carriage return without a line feed',
      ],
      'the reason of the refused change and the file that has no analysis';
};

subtest 'the help announces what the list and one shown mutant print' => sub {
    my $help = World::observe( ['--help'], cwd => copy_of('calc') )->{stdout};
    like $help, qr/^  list +Print the mutants and the refused changes without running a test$/m, 'the list';
    like $help, qr/^  show +Print one mutant, its last result, and its unified diff$/m,          'one shown mutant';
};

done_testing;
