package TaskGraph;
use v5.36;
use TOML::Tiny             ();
use Test::Mutation::Source ();

sub tasks () {
    my ( $data, $error ) = TOML::Tiny::from_toml( Test::Mutation::Source::read_bytes('mise.toml') );
    die "mise.toml: $error\n" if !defined $data;
    return $data->{tasks};
}

sub started ($command) {
    my @started;
    for my $line ( split /\n/, $command =~ s/\\\n\h*/ /gr ) {
        my ($group) = $line =~ /(?:\A|\h)mise run (\S.*)\z/ or next;
        push @started, map { /\A(\S+)/ } split /\h+:::\h+/, $group;
    }
    return @started;
}

sub reached ( $tasks, $name, $seen = {} ) {
    return if $seen->{$name}++;
    my $task     = $tasks->{$name} or die "no task is named $name\n";
    my $run      = $task->{run};
    my @commands = ref $run ? @$run : defined $run ? ($run) : ();
    my @below    = map { reached( $tasks, $_, $seen ) } @{ $task->{depends} || [] }, map { started($_) } @commands;
    return @below, { name => $name, env => $task->{env} || {}, commands => [ grep { !started($_) } @commands ] };
}

sub commands ( $tasks, $name ) {
    return map { $_->{commands}->@* } reached( $tasks, $name );
}

1;
