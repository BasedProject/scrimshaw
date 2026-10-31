#!/usr/bin/perl -Ilocal/lib/perl5/

use strict;
use warnings;
use attributes;
use Template;
use CGI;
use CGI::Session;
use DBI;
use SQL::Abstract;
use FindBin;

require "$FindBin::Bin/util.pl";

# XXX pretty sure i should be dying after redirect

sub MODIFY_CODE_ATTRIBUTES {
    # NOTE: perl auto calls this function when parsing attributes;
    #        it must return a list of unknown attributes
    my ($package, $code, @attrs) = @_;
    my @unknown;

    for my $a (@attrs) {
        unless ($a eq 'require_login') {
            push @unknown, $a;
        }
    }

    return @unknown;
}

our $cgi = CGI->new;
our $tt = Template->new({
    INCLUDE_PATH => 'www/'
}) or die "$Template::ERROR\n";

sub get_session {
    return CGI::Session->new("driver:file", undef, { Directory => '.cache/' })
        || die CGI::Session->errstr;
}

sub get_connection {
    return DBI->connect("dbi:SQLite:dbname=users.db", "", "", { RaiseError => 1, AutoCommit => 1 })
        || die $DBI::errstr;
}

sub is_authorized {
    my ($username, $password) = @_;

    my $dbh = get_connection();

    my $sth = $dbh->prepare("SELECT password FROM users WHERE username = ?");
    $sth->execute($username);

    my ($stored_password) = $sth->fetchrow_array;

    $sth->finish;
    $dbh->disconnect;

    return (defined $stored_password && $stored_password eq $password)
}

sub get_user {
    my ($username) = @_;

    my $dbh = get_connection();

    my $sth = $dbh->prepare("SELECT * FROM users WHERE username = ?");
    $sth->execute($username);

    my $myuser = $sth->fetchrow_hashref;

    unless ($myuser) { die; }

    $sth->finish;
    $dbh->disconnect;

    return $myuser;
}

# -- End points
sub do_index {
    print $cgi->header(-type => 'text/html', -charset => 'UTF-8');
    $tt->process('index.tt')
        or die $tt->error();
}

sub do_login {
    my $username = $cgi->param('username') // '';
    my $password = $cgi->param('password') // '';

    if (is_authorized($username, $password)) {
        my $session = get_session();
        $session->param('user' => $username);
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

sub do_profile_update : require_login {
    my ($user) = @_;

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
        $updates{password} = $new_password if defined $new_password;
    }

    if (%updates) {
        my $sql = SQL::Abstract->new;
        my ($stmt, @bind) = $sql->update('users', \%updates, { username => $user->{username} });

        my $dbh = get_connection();
        $dbh->do($stmt, undef, @bind);
        $dbh->disconnect;

        if (exists $updates{username}) {
            my $session = get_session();
            $session->param('user' => $updates{username});
            $session->flush();
        }
    }

    print $cgi->redirect('/profile');
}

sub do_profile : require_login {
    my ($user) = @_;

    print $cgi->header(-type => 'text/html', -charset => 'UTF-8');
    $tt->process('profile.tt', { username => $user->{username}, email => $user->{emil} })
        or die $tt->error();
}

sub do_404 {
    print $cgi->header(-status => '404 Not Found', -type => 'text/html', -charset => 'UTF-8');
    $tt->process('404.tt', {}) or die $tt->error();
}

# --- Routing

sub dispatch {
    my ($handler) = @_;
    my @attrs = attributes::get($handler);

    if (grep { $_ eq 'require_login' } @attrs) {
        my $username = get_session()->param('user');
        unless (defined $username) {
            print $cgi->redirect('/login');
            return;
        }
        my $user = get_user($username);

        $handler->($user);
    } else {
        $handler->();
    }
}

my %routes = (
    '/'          => \&do_index,
    '/login'     => \&do_login,
    '/profile'   => {
        GET  => \&do_profile,
        POST => \&do_profile_update,
    },
);

my $path   = $ENV{'PATH_INFO'} // '/';
my $method = $cgi->request_method;
if (exists $routes{$path}) {
    if (ref $routes{$path} eq 'CODE') {
        (noreturn(dispatch($routes{$path})))->();
    }

    if (exists $routes{$path}{$method}) {
        (noreturn(dispatch($routes{$path}{$method} // $routes{$path}{GET})))->();
    }

    die();
} else {
    (noreturn(dispatch(\&do_404)))->();
}
