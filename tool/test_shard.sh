#!/usr/bin/env bash
# Identical input ordering on every runner, regardless of checkout order.
set -euo pipefail
mapfile -t tests < <(git ls-files 'test/*_test.dart' | LC_ALL=C sort)
(( ${#tests[@]} > 0 ))
exec flutter test --no-pub --concurrency=3 --total-shards="$2" --shard-index="$1" "${tests[@]}"
