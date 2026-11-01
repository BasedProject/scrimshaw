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

## Configuration

Configuration is primarily accomplished through `config.ini`.

`config.default.ini` contains the default options and is actually read at start up.
You are recommended to not touch it,
instead write `config.ini` which automatically overrides it.

Available options:
- **core**: generic settings
    * *www-folder*: folder to read frontend files from.
      Allows for basic theming without changing tracked files.
- **user-fields**: disable or enable user data fields.
  Disabling is temporary, it does not effect the database state.
    * *profile-picture*
    * *email*
    * *phone*
    * *ssh-public-key*
