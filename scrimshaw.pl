#!/usr/bin/perl -Ilocal/lib/perl5/

use strict;
use warnings;
use Scalar::Util qw(refaddr);
use Template;
use CGI;
use CGI::Session;
use DBI;
use SQL::Abstract;
use FindBin;
use Crypt::PBKDF2;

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
    INCLUDE_PATH => 'www/'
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

sub hash_password {
    my ($password) = @_;
    return $PASSWORD_HASHER->generate($password // '');
}

sub password_matches {
    my ($stored_hash, $password) = @_;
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

    my %updates;
    if (($cgi->param('modify_username') // '') eq '1') {
        my $new_username = $cgi->param('username');
        $updates{username} = $new_username if defined $new_username;
    }

    if (($cgi->param('modify_email') // '') eq '1') {
        my $new_email = $cgi->param('email');
        $updates{emil} = $new_email if defined $new_email;
    }

    if (($cgi->param('modify_password') // '') eq '1') {
        my $new_password = $cgi->param('password');
        $updates{password} = hash_password($new_password) if defined $new_password;
    }

    if (%updates) {
        my $sql = SQL::Abstract->new;
        my ($stmt, @bind) = $sql->update('users', \%updates, { username => $user->{username} });

        my $dbh = get_connection();
        $dbh->do($stmt, undef, @bind);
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
        email     => $user->{emil},
    })
        or die $tt->error();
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
