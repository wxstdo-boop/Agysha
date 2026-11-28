#!/usr/bin/env bash
# Чистка рабочих каталогов вокруг репозитория.
#
# Зачем: облачный диск маленький (10 ГБ на всё), а `flutter build` и
# `flutter test` оставляют в каждом worktree по 200–700 МБ. За неделю работы
# диск забивается под ноль, и следующие сборки падают на нехватке места.
#
# Что удаляется (всё восстанавливается само):
#   build/, .dart_tool/, .gradle/ в каталоге репозитория и в соседних worktree;
#   /tmp/flutter_tools.* — временные каталоги тулчейна.
#
# Что НЕ удаляется никогда:
#   .git, исходники, бэкапы (../backups), ~/.pub-cache, /tmp/lemon_* —
#   это либо данные, либо кеш, который дешевле оставить, чем качать заново.
#
# Использование:
#   tool/clean_disk.sh           показать, что занимает место
#   tool/clean_disk.sh --apply   удалить перечисленное выше
set -euo pipefail

apply=0
[ "${1:-}" = "--apply" ] && apply=1

root="$(cd "$(dirname "$0")/.." && pwd)"
parent="$(dirname "$root")"

targets=()
for dir in "$root" "$parent"/*/; do
  for name in build .dart_tool .gradle; do
    [ -d "$dir/$name" ] && targets+=("$dir/$name")
  done
done
for dir in /tmp/flutter_tools.*; do
  [ -d "$dir" ] && targets+=("$dir")
done

if [ ${#targets[@]} -eq 0 ]; then
  echo "Чистить нечего."
  exit 0
fi

total=0
for t in "${targets[@]}"; do
  size=$(du -sm "$t" 2>/dev/null | cut -f1)
  total=$((total + size))
  printf '%6s МБ  %s\n' "$size" "$t"
done
echo "----"
echo "Всего: ${total} МБ"

if [ "$apply" -eq 0 ]; then
  echo "Это только отчёт. Удалить: tool/clean_disk.sh --apply"
  exit 0
fi

for t in "${targets[@]}"; do
  rm -rf "$t"
done
echo "Удалено ${total} МБ. Свободно:"
df -h "$root" | tail -1
