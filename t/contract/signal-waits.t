use v5.36;
use Test2::V0;
use File::Find ();
use lib 't/contract/lib';
use Sources;

subtest 'a wait of a second or more after a handler in its block is a late handler' => sub {
    is [
        Sources::late_handlers(
            q{local $SIG{HUP} = sub { print "on\n" }; print "ready\n"; Time::HiRes::sleep(3) while 1;})
      ],
      [ match qr/\AHUP handler before a wait of 3 seconds/ ], 'a worker that sleeps in Time::HiRes';
    is [ Sources::late_handlers(qq{my \$script = <<'PERL';\n\$SIG{TERM} = sub { exit 0 };\nsleep 30;\nPERL\n}) ],
      [ match qr/\ATERM handler before a wait of 30 seconds/ ], 'a script in a here document';
    is [ Sources::late_handlers(q{my $script = qq{\$SIG{TERM} = sub { exit 0 };\n$note sleep 30;};}) ],
      [ match qr/\ATERM handler/ ], 'a script in an interpolating string';
    is [ Sources::late_handlers(q{my $script = qq{\$SIG{TERM} = sub { exit 0 };\nsleep 30;};}) ],
      [ match qr/\ATERM handler before a wait of 30 seconds/ ], 'a sleep right after an escaped newline';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; sleep(0x10);}) ],
      [ match qr/\ATERM handler before a wait of 16 seconds/ ], 'a sleep of hexadecimal seconds';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; select undef, undef, undef, 30;}) ],
      [ match qr/\ATERM handler before a wait of 30 seconds/ ], 'a select with a long timeout';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; sleep;}) ],
      [ match qr/\ATERM handler before a wait with no bound/ ], 'a sleep without a bound';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; POSIX::pause();}) ],
      [ match qr/\ATERM handler before a wait with no bound/ ], 'a pause';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; sleep 30 or die "interrupted";}) ],
      [ match qr/\ATERM handler before a wait of 30 seconds/ ], 'a sleep before a low-precedence or';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; select undef, undef, undef, 30 or die "interrupted";}) ],
      [ match qr/\ATERM handler before a wait of 30 seconds/ ], 'a select before a low-precedence or';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; sleep 30 || die "interrupted";}) ],
      [ match qr/\ATERM handler before a wait of 30 seconds/ ], 'a sleep before an operator that ends its argument';
};

subtest 'a wait that runs a handler at once is no late handler' => sub {
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; select undef, undef, undef, 0.05 for 1 .. 600;}) ], [],
      'short slices of select';
    is [ Sources::late_handlers(q{local $SIG{HUP} = sub { print "on\n" }; Time::HiRes::sleep(0.05) while 1;}) ], [],
      'short slices of Time::HiRes';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; Time::HiRes::sleep(1e-2) for 1 .. 3000;}) ], [],
      'short slices in an exponent';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; select(undef, undef, undef, 0.05) for 1 .. 600;}) ], [],
      'short slices of select in parentheses';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; my $old = select STDERR;}) ], [], 'a select of a handle';
    is [ Sources::late_handlers(q{$SIG{TERM} = 'IGNORE'; sleep 30;}) ],                      [], 'an ignored signal';
    is [ Sources::late_handlers(q{if ( !fork ) { sleep 30; exit 0 } $SIG{TERM} = sub { exit 0 }; sleep 0.5;}) ], [],
      'a sleep in another block';
    is [ Sources::late_handlers(q{sleep 30; $SIG{TERM} = sub { exit 0 };}) ], [], 'a sleep before the handler';
    is [ Sources::late_handlers(q{local $SIG{ALRM} = sub { die "stalled\n" }; alarm 10; sleep 3;}) ], [],
      'a watchdog of the process itself';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; $clock->sleep(3);}) ], [], 'a method named sleep';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; my $value = $config->{sleep};}) ], [],
      'a hash key named sleep';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; my %delay = ( sleep => 3 );}) ], [],
      'a key named sleep before a fat comma';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; sub pause { return 0 }}) ], [], 'a sub named pause';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; sleep 0.05 or die "interrupted";}) ], [],
      'a short sleep before a low-precedence or';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; Time::HiRes::sleep 1 / 20 for 1 .. 600;}) ], [],
      'a sleep whose argument a tighter operator continues';
};

subtest 'no test sleeps long after it installs a handler' => sub {
    my @files;
    File::Find::find( { no_chdir => 1, wanted => sub { push @files, $_ if /\.(?:t|pm)\z/ } }, 't' );
    my @late;

    # The samples of this file are the scripts that the check rejects.
    for my $file ( grep { $_ ne 't/contract/signal-waits.t' } sort @files ) {
        my $text = Sources::slurp($file);
        next if $text !~ /\$SIG\{/;
        my @found = Sources::late_handlers($text);
        push @late, map { "$file: $_" } @found;
    }
    is \@late, [], 'every test that handles a signal waits in short slices after its handler';
};

done_testing;
