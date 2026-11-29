#!/usr/bin/env python3
"""Не даёт расти тестам, которые читают исходник строками.

Тест вида `expect(src.contains('RepaintBoundary'), isTrue)` ломается от
переименования приватного метода и при этом проходит, если нужное слово
осталось в файле. Для нового поведения нужен поведенческий тест: отрендерить
виджет, нажать, проверить результат.

Но часть проверок законно живёт на тексте: манифест Android, XML-цвета,
workflow-файлы, shell-скрипты — их виджет-тест не монтирует. Такие файлы
перечислены в `tool/test_source_allowlist.txt` с причиной. Список обязан
только сокращаться: устаревшая запись (файл больше не читает исходник) —
тоже ошибка.

    python3 tool/check_test_sources.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ALLOWLIST = ROOT / "tool" / "test_source_allowlist.txt"

# Что считаем чтением исходника: вызов файлового чтения плюс путь в дерево
# проекта. `File('/tmp/...')` в тестах хранилища под это не попадает.
PATH_RE = re.compile(
    r"""['"](?:lib|android|third_party|tool|fdroid)/[^'"]*['"]"""
    r"""|['"]pubspec\.yaml['"]|['"]\.github/[^'"]*['"]"""
)
READ_RE = re.compile(r"readLibrary\s*\(|\bFile\s*\(")


def reads_sources(path: Path) -> bool:
    """Файл читает исходник, если в нём есть и вызов чтения, и путь в дерево.

    Проверка намеренно грубая: путь может лежать в переменной
    (`const p = 'lib/...'; File(p)`), поэтому искать литерал строго внутри
    вызова нельзя — скан проскочит. Цена грубости — лишняя запись в
    allowlist с причиной, и это лучше, чем пропущенный скан.
    """
    text = path.read_text(encoding="utf-8")
    return bool(READ_RE.search(text) and PATH_RE.search(text))


def load_allowlist() -> dict[str, str]:
    entries: dict[str, str] = {}
    for line in ALLOWLIST.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        name, _, reason = line.partition("|")
        entries[name.strip()] = reason.strip()
    return entries


def main() -> int:
    allowed = load_allowlist()
    offenders = {
        path.relative_to(ROOT).as_posix()
        for path in (ROOT / "test").rglob("*.dart")
        if reads_sources(path)
    }

    new = sorted(offenders - set(allowed))
    stale = sorted(set(allowed) - offenders)
    undocumented = sorted(name for name, reason in allowed.items() if not reason)

    for name in new:
        print(
            f"check_test_sources: {name} читает исходник строками.\n"
            "  Новое поведение проверяется поведенческим тестом. Если файл\n"
            "  читает манифест/XML/скрипт, которого нет в виджет-тесте, добавь\n"
            "  его в tool/test_source_allowlist.txt с причиной.",
            file=sys.stderr,
        )
    for name in stale:
        print(
            f"check_test_sources: {name} больше не читает исходник — "
            "уберите строку из allowlist, список должен сокращаться",
            file=sys.stderr,
        )
    for name in undocumented:
        print(f"check_test_sources: у {name} в allowlist нет причины", file=sys.stderr)

    if new or stale or undocumented:
        return 1

    print(f"Сканов исходника: {len(offenders)}, все в allowlist с причиной.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
