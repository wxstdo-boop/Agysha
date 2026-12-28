#!/usr/bin/env bash
# Flutter's built-in sharding partitions individual tests. Assign whole
# files instead so each suite is compiled and loaded on only one runner.
set -euo pipefail
index=$1
total=$2
(( index >= 0 && index < total ))
mapfile -t tests < <(git ls-files 'test/*_test.dart' | LC_ALL=C sort)
shard=()
for ((i = index; i < ${#tests[@]}; i += total)); do
  shard+=("${tests[i]}")
done
(( ${#shard[@]} > 0 ))
exec flutter test --no-pub --concurrency=3 "${shard[@]}"
