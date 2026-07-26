#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)

if grep -Fqx '  cosmic-workspaces,' "$root/debian/control"; then
    printf '%s\n' 'cosmic-workspaces must not be a cosmic-session dependency' >&2
    exit 1
fi

if grep -Fq 'start_component("cosmic-workspaces"' "$root/src/main.rs"; then
    printf '%s\n' 'cosmic-session must not launch cosmic-workspaces' >&2
    exit 1
fi

printf '%s\n' 'cosmic-workspaces dependency/runtime regression: PASS'
