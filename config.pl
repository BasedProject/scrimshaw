package Scrimshaw::Config;

use strict;
use warnings;
use feature 'signatures';
use File::Spec;
use FindBin;
use Config::INI::Reader::Ordered;

sub read_config {
    my @optional_fields = qw(profile-picture email phone ssh-public-key);
    my %whitelist = map { $_ => 1 } @optional_fields;
    my $config = {
        'user-fields' => { map { $_ => 1 } @optional_fields },
    };
    my $default_file = File::Spec->catfile($FindBin::Bin, 'config.default.ini');
    my $user_file = File::Spec->catfile($FindBin::Bin, 'config.ini');

    my @config_array;
    push @config_array, @{ Config::INI::Reader::Ordered->read_file($default_file) };
    push @config_array, @{ Config::INI::Reader::Ordered->read_file($user_file) } if -f $user_file;

    for my $pair (@config_array) {
        my ($section, $keys) = @$pair;
        next unless $section eq 'user-fields';

        for my $key (keys %$keys) {
            die "Unknown key in [user-fields]: $key\n" unless $whitelist{$key};
            my $value = lc $keys->{$key};
            die "[user-fields] $key must be true or false\n"
                unless $value eq 'true' || $value eq 'false';
            $config->{'user-fields'}{$key} = $value eq 'true' ? 1 : 0;
        }
    }

    $main::GLOBAL_CONFIG = $config;
    return $config;
}

sub user_field_enabled ($field) {
    return $main::GLOBAL_CONFIG->{'user-fields'}{$field} ? 1 : 0;
}

1;