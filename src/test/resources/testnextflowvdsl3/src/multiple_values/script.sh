#!/bin/bash

# copy the params json so the test can check the types of the multiple values
cp "$VIASH_WORK_PARAMS" "$par_output"

# multiple input files (local and remote) should be staged as local files
for file in "${par_files[@]}"; do
  if [ ! -f "$file" ]; then
    echo "Input file '$file' does not exist" >&2
    exit 1
  fi
done

for out in "${par_outputs[@]}"; do
  for i in 0 1; do
    echo "content $i" > "${out//\*/$i}"
  done
done
