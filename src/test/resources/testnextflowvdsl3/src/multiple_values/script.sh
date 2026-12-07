#!/bin/bash

# copy the params json so the test can check the types of the multiple values
cp "$VIASH_WORK_PARAMS" "$par_output"

for out in "${par_outputs[@]}"; do
  for i in 0 1; do
    echo "content $i" > "${out//\*/$i}"
  done
done
