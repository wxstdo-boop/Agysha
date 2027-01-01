#!/usr/bin/env bash
# Separate integration suite. Never run implicitly on release or pull_request.
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
  question) args=(--plain-name 'LIVE: вопрос по коду') ;;
  all-with-draft-prs) args=() ;;
  *) echo 'Использование: bash tool/forge_live.sh question | all-with-draft-prs' >&2
     echo 'Первый режим обращается к внешнему ИИ. Второй также создаёт ветки и черновики PR в wxstdo-boop/Agysha.' >&2
     exit 2 ;;
esac
: "${GITHUB_TOKEN:?Нужен GITHUB_TOKEN в окружении процесса}"
FORGE_LIVE=1 flutter test --concurrency=1 test/live_forge_test.dart "${args[@]}"
