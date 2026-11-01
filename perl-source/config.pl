package Scrimshaw::Config;

use strict;
use warnings;
use feature 'signatures';
use File::Spec;
use FindBin;
use Config::INI::Reader::Ordered;

sub read_config {
    my $project_root = File::Spec->rel2abs(File::Spec->catdir($FindBin::Bin, File::Spec->updir));
    my @optional_fields = qw(profile-picture email phone ssh-public-key);
    my %whitelist = map { $_ => 1 } @optional_fields;
    my $config = {
        core => { 'www-folder' => 'www/' },
        'user-fields' => { map { $_ => 1 } @optional_fields },
    };
    my %core_whitelist = ('www-folder' => 1);
    my $default_file = File::Spec->catfile($project_root, 'config.default.ini');
    my $user_file = File::Spec->catfile($project_root, 'config.ini');

    my @config_array;
    push @config_array, @{ Config::INI::Reader::Ordered->read_file($default_file) };
    push @config_array, @{ Config::INI::Reader::Ordered->read_file($user_file) } if -f $user_file;

    for my $pair (@config_array) {
        my ($section, $keys) = @$pair;
        if ($section eq 'core') {
            for my $key (keys %$keys) {
                die "Unknown key in [core]: $key\n" unless $core_whitelist{$key};
                die "[core] $key must not be empty\n" unless length $keys->{$key};
                $config->{core}{$key} = $keys->{$key};
            }
        } elsif ($section eq 'user-fields') {
            for my $key (keys %$keys) {
                die "Unknown key in [user-fields]: $key\n" unless $whitelist{$key};
                my $value = lc $keys->{$key};
                die "[user-fields] $key must be true or false\n"
                    unless $value eq 'true' || $value eq 'false';
                $config->{'user-fields'}{$key} = $value eq 'true' ? 1 : 0;
            }
        }
    }

    $config->{core}{'www-folder'} = File::Spec->rel2abs(
        $config->{core}{'www-folder'},
        $project_root,
    );

    $main::GLOBAL_CONFIG = $config;
    return $config;
}

sub user_field_enabled ($field) {
    return $main::GLOBAL_CONFIG->{'user-fields'}{$field} ? 1 : 0;
}

1;
