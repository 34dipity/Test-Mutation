package TiedCounter;
use v5.36;

# A tied scalar that counts its reads and writes, so a test can compare what two operators do to a tied variable.

sub TIESCALAR ( $class, $value ) {
    return bless { value => $value, fetches => 0, stores => 0 }, $class;
}

sub FETCH ($self) {
    $self->{fetches}++;
    return $self->{value};
}

sub STORE ( $self, $value ) {
    $self->{stores}++;
    $self->{value} = $value;
    return;
}

1;
