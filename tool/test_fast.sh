#!/usr/bin/env bash
# Локальная проверка изменённых файлов и дымовые тесты.
# tool/test_fast.sh            — по изменениям против HEAD
# tool/test_fast.sh --all      — полный прогон
# tool/test_fast.sh lib/screens/profile_screen.dart  — явные пути
set -euo pipefail

cd "$(dirname "$0")/.."

run_all() {
  exec flutter test -j 1 --reporter compact
}

if [[ "${1:-}" == "--all" ]]; then
  run_all
fi

if [[ $# -gt 0 ]]; then
  changed=("$@")
else
  tracked=$(git diff --name-only HEAD)
  untracked=$(git ls-files --others --exclude-standard)
  mapfile -t changed < <(printf '%s\n' "$tracked" "$untracked")
fi

declare -A picked=()

pick() {
  if [[ -f "$1" && "$1" == *_test.dart ]]; then
    picked["$1"]=1
  fi
}

for path in "${changed[@]}"; do
  case "$path" in
    test/*_test.dart)
      pick "$path"
      ;;
    test/*|pubspec.yaml|pubspec.lock|analysis_options.yaml|assets/*|android/*|third_party/*)
      echo "Правка затрагивает общую конфигурацию или тестовые зависимости. Запускаю полный набор."
      run_all
      ;;
    lib/*.dart)
      base=${path##*/}
      stem=${base%.dart}
      pascal=$(printf '%s' "$stem" | awk -F_ '{for(i=1;i<=NF;i++) printf "%s", toupper(substr($i,1,1)) substr($i,2)}')
      patterns=(-e "$base")
      # Короткие слова вроде Main дают слишком много совпадений.
      if [[ ${#pascal} -ge 6 ]]; then
        patterns+=(-e "$pascal")
      fi
      hits=$(grep -rlF --include='*_test.dart' "${patterns[@]}" -- test/) || [[ $? -eq 1 ]]
      if [[ -z "$hits" && ! -f "test/${stem}_test.dart" ]]; then
        printf 'Связанные тесты для %s не найдены. Запускаю полный набор.\n' "$path"
        run_all
      fi
      while IFS= read -r hit; do
        pick "$hit"
      done <<< "$hits"
      pick "test/${stem}_test.dart"
      ;;
  esac
done

if [[ ${#picked[@]} -eq 0 ]]; then
  echo "Связанные тесты не найдены. Запускаю полный набор."
  run_all
fi

# Общий старт, логирование и конфигурация сборки.
for smoke in \
  test/swallow_test.dart \
  test/boot_backdrop_colors_test.dart \
  test/widget_polish_behaviour_test.dart \
  test/startup_*_test.dart; do
  pick "$smoke"
done

mapfile -t files < <(printf '%s\n' "${!picked[@]}" | LC_ALL=C sort)
printf 'Файлов в прогоне: %s\n' "${#files[@]}"
printf '  %s\n' "${files[@]:0:20}"
exec flutter test -j 1 --reporter compact "${files[@]}"
