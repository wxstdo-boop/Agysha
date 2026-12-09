#!/usr/bin/env bash
# Убирает кэш тестов Agysha при заполнении диска.
# --force запускает уборку без порога, --watch проверяет диск каждые 10 минут.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd -P)"
threshold="${DISK_GUARD_PERCENT:-85}"
mode="${1:-auto}"

if [[ ! "$threshold" =~ ^([1-9][0-9]?|100)$ ]]; then
  echo "DISK_GUARD_PERCENT должен быть целым числом от 1 до 100." >&2
  exit 2
fi

check_disk() {
  local used
  used=$(df --output=pcent "$root" | tail -1 | tr -dc '0-9')
  if (( used >= threshold )); then
    "$root/tool/clean_disk.sh" --apply --test-cache
  fi
}

case "$mode" in
  auto) check_disk ;;
  --force) "$root/tool/clean_disk.sh" --apply --test-cache ;;
  --watch)
    while true; do
      check_disk
      sleep 600
    done
    ;;
  *)
    printf 'Использование: %s [--force|--watch]\n' "$0" >&2
    exit 2
    ;;
esac
