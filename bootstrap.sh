#!/bin/sh
set -eu

cd "$(dirname "$0")"

carton install
mkdir -p .cache

if [ -e users.db ]; then
    printf '%s\n' 'Warning: users.db already exists; leaving it unchanged.' >&2
else
    sqlite3 users.db < schema.sql
fi