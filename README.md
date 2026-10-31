# Scrimshaw
> Scrimshaw is simple Identity Management System.

## What is an Identity Management System?
An Identity Management System or IMS is a service
which is dedicated for managing users and authentication.
Other examples would include `Keycloak` or `Authentik`
(both of which are shit).

The idea is, that instead of reimplementing user management for every web service ever
for the rest of time -oh God it never ends, please make it stop-
it is done once and runs as a separate service.

This also allows for sharing accounts between applications.

### What is to be understood under management?
* registration
* detail modification
* email verification
* session token generation

### Storage
Scrimshaw stores all users in a sqlite database named `users.db`.
Dependent services can query this database.
It is structured according to the script `schema.sql`.

`.cache/` contains session tokens for all logged in users.
Similarly, this can be read.

---

## Installation

System dependencies:
* sqlite3
* lighttpd
* carton

Steps:
```sh
./bootstrap.sh
./scrimshaw
```

Run `./clean-cache.sh` to remove stored sessions.

---

XXX: some sort of remote protocol should be supported too in the future,
probably oauth2;
currently i just refuse to implement user CRUD yet again for my trusted service
