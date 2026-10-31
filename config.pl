package Scrimshaw::Config;

use strict;
use warnings;
use File::Spec;
use FindBin;
use Config::INI::Reader::Ordered;

sub read_config {
    my $config = {};
    my $default_file = File::Spec->catfile($FindBin::Bin, 'config.default.ini');
    my $user_file = File::Spec->catfile($FindBin::Bin, 'config.ini');

    my %whitelist = map { $_ => 1 } qw(
        salt
    );

    my @config_array;
    push @config_array, @{ Config::INI::Reader::Ordered->read_file($default_file) };
    push @config_array, @{ Config::INI::Reader::Ordered->read_file($user_file) } if -f $user_file;

    for my $pair (@config_array) {
        my ($section, $keys) = @$pair;
        for my $key (keys %$keys) {
            next unless $whitelist{$key};
            $config->{$key} = $keys->{$key};
        }
    }

    $main::GLOBAL_CONFIG = $config;
    return $config;
}

1;