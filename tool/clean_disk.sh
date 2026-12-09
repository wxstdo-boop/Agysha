#!/usr/bin/env bash
# По умолчанию показывает размер воспроизводимых кэшей этого checkout.
# --apply удаляет их, --test-cache ограничивает уборку кэшем тестов.
set -euo pipefail

apply=0
test_cache_only=0
for arg in "$@"; do
  case "$arg" in
    --apply) apply=1 ;;
    --test-cache) test_cache_only=1 ;;
    *)
      printf 'Использование: %s [--apply] [--test-cache]\n' "$0" >&2
      exit 2
      ;;
  esac
done

root="$(cd "$(dirname "$0")/.." && pwd -P)"
if [[ $test_cache_only -eq 1 ]]; then
  cache_paths=(build/test_cache build/unit_test_assets)
else
  cache_paths=(build .dart_tool .gradle android/.gradle android/.kotlin)
fi

targets=()
total=0
for path in "${cache_paths[@]}"; do
  target="$root/$path"
  # Кэш может быть перенесён на другой диск через симлинк.
  if [[ -d "$target" && ! -L "$target" && ! -L "$(dirname "$target")" ]]; then
    size=$(du -sm -- "$target" | cut -f1)
    targets+=("$target")
    total=$((total + size))
    printf '%6s МБ  %s\n' "$size" "$target"
  fi
done

if [[ ${#targets[@]} -eq 0 ]]; then
  echo "Кэшей для уборки нет."
  exit 0
fi

printf 'Всего: %s МБ\n' "$total"
if [[ $apply -eq 0 ]]; then
  echo "Это только отчёт. Для уборки передайте --apply."
  exit 0
fi

# Flutter под Linux запускается как dartvm flutter_tools.snapshot.
if pgrep -f 'flutter_tools\.snapshot (test|build|run)([[:space:]]|$)|flutter_tester|GradleWrapperMain' >/dev/null; then
  echo "Уборка пропущена: выполняется тест, сборка или запуск приложения."
  exit 0
fi

rm -rf -- "${targets[@]}"
printf 'Удалено кэшей на %s МБ. Свободное место:\n' "$total"
df -h "$root" | tail -1
