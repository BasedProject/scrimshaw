sub cat {
    my ($file) = @_;

    unless (-e $file) {
        warn "File '$file' does not exist\n";
        return;
    }

    open my $fh, '<', $file or die "Cannot open '$file': $!";
    binmode $fh;
    local $/;
    my $content = <$fh>;
    close $fh;

    print $content;
}

# questionable
sub noreturn {
    my ($sub) = @_;
    return sub {
        $sub->();
        exit;
    };
}

1;
