package ModelTable;
use v5.36;

sub rows ($path) {
    open my $file, '<', $path or die "read $path: $!";
    my %rows;
    while ( defined( my $line = readline $file ) ) {
        chomp $line;
        my ( $kind, @cells ) = split /\t/, $line;
        push $rows{$kind}->@*, \@cells;
    }
    close $file or die "close $path: $!";
    return \%rows;
}

1;
