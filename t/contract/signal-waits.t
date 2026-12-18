use v5.36;
use Test2::V0;
use File::Find ();
use lib 't/contract/lib';
use Sources;

subtest 'a sleep of a second or more after a handler in its block is a late handler' => sub {
    is [
        Sources::late_handlers(
            q{local $SIG{HUP} = sub { print "on\n" }; print "ready\n"; Time::HiRes::sleep(3) while 1;})
      ],
      [ match qr/\AHUP handler before a sleep of 3 seconds/ ], 'a worker that sleeps in Time::HiRes';
    is [ Sources::late_handlers(qq{my \$script = <<'PERL';\n\$SIG{TERM} = sub { exit 0 };\nsleep 30;\nPERL\n}) ],
      [ match qr/\ATERM handler before a sleep of 30 seconds/ ], 'a script in a here document';
    is [ Sources::late_handlers(q{my $script = qq{\$SIG{TERM} = sub { exit 0 };\n$note sleep 30;};}) ],
      [ match qr/\ATERM handler/ ], 'a script in an interpolating string';
};

subtest 'a wait that runs a handler at once is no late handler' => sub {
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; select undef, undef, undef, 0.05 for 1 .. 600;}) ], [],
      'short slices of select';
    is [ Sources::late_handlers(q{local $SIG{HUP} = sub { print "on\n" }; Time::HiRes::sleep(0.05) while 1;}) ], [],
      'short slices of Time::HiRes';
    is [ Sources::late_handlers(q{$SIG{TERM} = 'IGNORE'; sleep 30;}) ], [], 'an ignored signal';
    is [ Sources::late_handlers(q{if ( !fork ) { sleep 30; exit 0 } $SIG{TERM} = sub { exit 0 }; sleep 0.5;}) ], [],
      'a sleep in another block';
    is [ Sources::late_handlers(q{sleep 30; $SIG{TERM} = sub { exit 0 };}) ], [], 'a sleep before the handler';
    is [ Sources::late_handlers(q{local $SIG{ALRM} = sub { die "stalled\n" }; alarm 10; sleep 3;}) ], [],
      'a watchdog of the process itself';
    is [ Sources::late_handlers(q{$SIG{TERM} = sub { exit 0 }; $clock->sleep(3);}) ], [], 'a method named sleep';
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
