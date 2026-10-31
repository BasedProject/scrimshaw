#!/bin/sh
set -eu

cd "$(dirname "$0")"
mkdir -p .cache
find .cache -mindepth 1 -delete