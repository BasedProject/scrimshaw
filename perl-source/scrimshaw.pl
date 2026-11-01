#!/usr/bin/perl

use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../local/lib/perl5";
use File::Spec;
use feature 'signatures';
use Scalar::Util qw(refaddr);
use Template;
use CGI;
use CGI::Session;
use DBI;
use SQL::Abstract;
use Crypt::PBKDF2;

my $PROJECT_ROOT = File::Spec->rel2abs(File::Spec->catdir($FindBin::Bin, File::Spec->updir));
chdir $PROJECT_ROOT or die "Cannot change to project root '$PROJECT_ROOT': $!";

require "$FindBin::Bin/util.pl";
require "$FindBin::Bin/config.pl";

our $GLOBAL_CONFIG;
Scrimshaw::Config::read_config();

our %REQUIRE_LOGIN;

sub MODIFY_CODE_ATTRIBUTES {
    my ($package, $code, @attrs) = @_;
    my @unknown;

    for my $attr (@attrs) {
        if ($attr eq 'require_login') {
            $REQUIRE_LOGIN{refaddr($code)} = 1;
        } else {
            push @unknown, $attr;
        }
    }

    return @unknown;
}

our $cgi = CGI->new;
our $tt = Template->new({
    INCLUDE_PATH => $GLOBAL_CONFIG->{core}{'www-folder'}
}) or die "$Template::ERROR\n";

sub get_session {
    return CGI::Session->new("driver:file", undef, $cgi, { Directory => '.cache/' })
        || die CGI::Session->errstr;
}

sub get_connection {
    return DBI->connect("dbi:SQLite:dbname=users.db", "", "", { RaiseError => 1, AutoCommit => 1 })
        || die $DBI::errstr;
}

our $PASSWORD_HASHER = Crypt::PBKDF2->new(
    hash_class => 'HMACSHA2',
    hash_args => { sha_size => 256 },
    iterations => 600000,
    salt_len => 16,
    output_len => 32,
);

sub hash_password ($password) {
    return $PASSWORD_HASHER->generate($password // '');
}

sub password_matches ($stored_hash, $password) {
    return 0 unless defined $stored_hash && $stored_hash =~ /^\{X-PBKDF2\}/;

    return eval {
        $PASSWORD_HASHER->validate($stored_hash, $password // '');
    } ? 1 : 0;
}

sub is_authorized {
    my ($username, $password) = @_;

    my $dbh = get_connection();

    my $sth = $dbh->prepare("SELECT password FROM users WHERE username = ?");
    $sth->execute($username);

    my ($stored_password) = $sth->fetchrow_array;

    $sth->finish;
    $dbh->disconnect;

    return password_matches($stored_password, $password);
}

sub get_user {
    my ($username) = @_;

    my $dbh = get_connection();

    my $sth = $dbh->prepare("SELECT * FROM users WHERE username = ?");
    $sth->execute($username);

    my $myuser = $sth->fetchrow_hashref;

    $sth->finish;
    $dbh->disconnect;

    return $myuser;
}

sub uploaded_picture_mime ($contents) {
    return 'image/png' if substr($contents, 0, 8) eq "\x89PNG\r\n\x1a\n";
    return 'image/jpeg' if substr($contents, 0, 3) eq "\xff\xd8\xff";
    return 'image/gif' if substr($contents, 0, 6) =~ /^GIF8[79]a$/;
    return;
}

sub render_profile_error ($user, $error) {
    print $cgi->header(-status => '400 Bad Request', -type => 'text/html', -charset => 'UTF-8');
    $tt->process('profile.tt', {
        logged_in => 1,
        username => $user->{username},
        email => $user->{email},
        phone => $user->{phone},
        ssh_public_key => $user->{ssh_public_key},
        show_profile_picture => Scrimshaw::Config::user_field_enabled('profile-picture'),
        show_email => Scrimshaw::Config::user_field_enabled('email'),
        show_phone => Scrimshaw::Config::user_field_enabled('phone'),
        show_ssh_public_key => Scrimshaw::Config::user_field_enabled('ssh-public-key'),
        has_profile_picture => defined $user->{profile_picture} && length $user->{profile_picture},
        error => $error,
    }) or die $tt->error();
}

# -- End points
sub do_index {
    my %vars;
    if (defined $cgi->cookie('CGISESSID')) {
        my $session = get_session();
        my $username = $session->param('user');
        my $authenticated = $session->param('authenticated')
            || (defined $username && length $username);

        if ($authenticated && defined $username) {
            my $user = get_user($username);
            if ($user) {
                %vars = (logged_in => 1, username => $user->{username});
            }
        }
    }

    print $cgi->header(-type => 'text/html', -charset => 'UTF-8');
    $tt->process('index.tt', \%vars)
        or die $tt->error();
}

sub do_login {
    my $username = $cgi->param('username') // '';
    my $password = $cgi->param('password') // '';

    if (is_authorized($username, $password)) {
        my $session = get_session();
        $session->param('user' => $username);
        $session->param('authenticated' => 1);
        $session->flush();
        print $cgi->header(
            -location => '/profile',
            -cookie  => $session->cookie
        );

    } else {
        # XXX should redirect
        my $vars = { error => 1 };
        print $cgi->header(-type => 'text/html', -charset => 'UTF-8');
        $tt->process('index.tt', $vars)
            or die $tt->error();
    }
}

sub do_logout : require_login {
    if (defined $cgi->cookie('CGISESSID')) {
        my $session = get_session();
        $session->delete();
        $session->flush();
    }

    my $cookie = $cgi->cookie(
        -name => 'CGISESSID',
        -value => '',
        -expires => '-1d',
        -path => '/',
    );
    print $cgi->header(-location => '/', -cookie => $cookie);
}

sub do_profile_update : require_login {
    my ($user, $session) = @_;

    my ($picture_contents, $picture_mime);
    if (Scrimshaw::Config::user_field_enabled('profile-picture')) {
        if (my $upload = $cgi->upload('profile_picture')) {
            binmode $upload;
            {
                local $/;
                $picture_contents = <$upload>;
            }
            $picture_contents //= '';
            $picture_mime = uploaded_picture_mime($picture_contents);
            unless (defined $picture_mime) {
                render_profile_error($user, 'Please upload a PNG, JPG, or GIF image.');
                return;
            }
        }
    }

    my %updates;
    if (($cgi->param('modify_username') // '') eq '1') {
        my $new_username = $cgi->param('username');
        $updates{username} = $new_username if defined $new_username;
    }

    if (Scrimshaw::Config::user_field_enabled('email')
            && ($cgi->param('modify_email') // '') eq '1') {
        my $new_email = $cgi->param('email');
        $updates{email} = $new_email if defined $new_email;
    }

    if (Scrimshaw::Config::user_field_enabled('phone')
            && ($cgi->param('modify_phone') // '') eq '1') {
        my $new_phone = $cgi->param('phone');
        $updates{phone} = $new_phone if defined $new_phone;
    }

    if (Scrimshaw::Config::user_field_enabled('ssh-public-key')
            && ($cgi->param('modify_ssh_public_key') // '') eq '1') {
        my $new_ssh_public_key = $cgi->param('ssh_public_key');
        $updates{ssh_public_key} = $new_ssh_public_key if defined $new_ssh_public_key;
    }

    if (($cgi->param('modify_password') // '') eq '1') {
        my $new_password = $cgi->param('password');
        $updates{password} = hash_password($new_password) if defined $new_password;
    }

    if (%updates || defined $picture_contents) {
        my $sql = SQL::Abstract->new;
        my $dbh = get_connection();

        my $ok = eval {
            $dbh->begin_work;
            if (%updates) {
                my ($stmt, @bind) = $sql->update('users', \%updates, { username => $user->{username} });
                $dbh->do($stmt, undef, @bind);
            }
            if (defined $picture_contents) {
                my $sth = $dbh->prepare('UPDATE users SET profile_picture = ?, profile_picture_mime = ? WHERE id = ?');
                $sth->bind_param(1, $picture_contents, DBI::SQL_BLOB);
                $sth->bind_param(2, $picture_mime);
                $sth->bind_param(3, $user->{id});
                $sth->execute();
                $sth->finish;
            }
            $dbh->commit;
            1;
        };
        unless ($ok) {
            my $error = $@;
            eval { $dbh->rollback };
            $dbh->disconnect;
            die $error;
        }
        $dbh->disconnect;

        if (exists $updates{username}) {
            $session->param('user' => $updates{username});
            $session->flush();
        }
    }

    print $cgi->redirect('/profile');
}

sub do_profile : require_login {
    my ($user) = @_;

    print $cgi->header(-type => 'text/html', -charset => 'UTF-8');
    $tt->process('profile.tt', {
        logged_in => 1,
        username  => $user->{username},
        email     => $user->{email},
        phone     => $user->{phone},
        ssh_public_key => $user->{ssh_public_key},
        show_profile_picture => Scrimshaw::Config::user_field_enabled('profile-picture'),
        show_email => Scrimshaw::Config::user_field_enabled('email'),
        show_phone => Scrimshaw::Config::user_field_enabled('phone'),
        show_ssh_public_key => Scrimshaw::Config::user_field_enabled('ssh-public-key'),
        has_profile_picture => defined $user->{profile_picture} && length $user->{profile_picture},
    })
        or die $tt->error();
}

sub do_profile_picture : require_login ($user) {
    my $mime = $user->{profile_picture_mime} // '';

    unless (Scrimshaw::Config::user_field_enabled('profile-picture')
            && defined $user->{profile_picture} && length $user->{profile_picture}
            && $mime =~ m{\Aimage/(?:png|jpeg|gif)\z}) {
        print $cgi->header(-status => '404 Not Found', -type => 'text/plain', -charset => 'UTF-8');
        return;
    }

    binmode STDOUT;
    print $cgi->header(-type => $mime, -content_length => length($user->{profile_picture}));
    print $user->{profile_picture};
}

sub do_403 {
    print $cgi->header(-status => '403 Forbidden', -type => 'text/html', -charset => 'UTF-8');
    $tt->process('403.tt', {}) or die $tt->error();
}

sub do_404 {
    print $cgi->header(-status => '404 Not Found', -type => 'text/html', -charset => 'UTF-8');
    $tt->process('404.tt', {}) or die $tt->error();
}

# --- Routing

sub dispatch {
    my ($handler) = @_;

    if ($REQUIRE_LOGIN{refaddr($handler)}) {
        my $session = get_session();
        my $username = $session->param('user');
        my $authenticated = $session->param('authenticated')
            || (defined $username && length $username);

        unless ($authenticated && defined $username) {
            do_403();
            return;
        }
        my $user = get_user($username);
        unless ($user) {
            do_403();
            return;
        }

        $handler->($user, $session);
    } else {
        $handler->();
    }
}

my %routes = (
    '/'          => \&do_index,
    '/login'     => \&do_login,
    '/logout'    => { POST => \&do_logout },
    '/profile'   => {
        GET  => \&do_profile,
        POST => \&do_profile_update,
    },
    '/profile-picture' => { GET => \&do_profile_picture },
);

my $path   = $ENV{'PATH_INFO'} // '/';
my $method = $cgi->request_method;
if (exists $routes{$path}) {
    if (ref $routes{$path} eq 'CODE') {
        dispatch($routes{$path});
    } elsif (exists $routes{$path}{$method}) {
        dispatch($routes{$path}{$method});
    } else {
        die();
    }
} else {
    dispatch(\&do_404);
}
