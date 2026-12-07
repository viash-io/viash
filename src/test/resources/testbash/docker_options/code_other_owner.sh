#!/usr/bin/env bash

# VIASH START
par_output="output.txt"
# VIASH END

set -e

# Write the output file and give it to another user, as happens when
# the image has a non-root USER or a process drops its privileges.
echo "Hello World!" > "$par_output"
chown 1234:1234 "$par_output"
