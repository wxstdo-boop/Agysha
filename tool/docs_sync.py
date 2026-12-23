#!/usr/bin/env python3
"""Держит числа и версии в документации синхронными с кодом.

Числа в README, ARCHITECTURE, TESTS и MAINTENANCE уже трижды расходились с
репозиторием (199→234→245→424 теста, 33→39→42→75 файла, 49→56→65
компонентов), а версия Flutter в бейдже отставала от CI. Поэтому цифры не
переписываются руками: этот скрипт считает их по исходникам и либо проверяет
документацию (режим по умолчанию), либо обновляет её (--write).

Проверяется в CI (job `docs` в `.github/workflows/ci.yml`), поэтому
расхождение валит сборку, а не живёт месяцами.

    python3 tool/docs_sync.py           # проверка, код 1 при расхождении
    python3 tool/docs_sync.py --write   # обновить документацию
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def read(path: str) -> str:
    # newline="" сохраняет исходные переводы строк; в памяти работаем с \n,
    # иначе `\r` попадёт в конец строки и сломает `$` в шаблонах.
    with (ROOT / path).open(encoding="utf-8", newline="") as source:
        return source.read().replace("\r\n", "\n")


def write(path: str, text: str) -> None:
    target = ROOT / path
    with target.open(encoding="utf-8", newline="") as source:
        raw = source.read()
    newline = "\r\n" if "\r\n" in raw else "\n"
    target.write_text(
        text.replace("\n", newline), encoding="utf-8", newline=""
    )


def flutter_version() -> str:
    match = re.search(r"flutter-version:\s*'([^']+)'", read(".github/workflows/ci.yml"))
    if not match:
        raise SystemExit("docs_sync: не нашёл flutter-version в ci.yml")
    return match.group(1)


def pubspec_version() -> tuple[str, str]:
    match = re.search(r"^version:\s*(\S+)", read("pubspec.yaml"), re.MULTILINE)
    if not match:
        raise SystemExit("docs_sync: не нашёл version в pubspec.yaml")
    name, _, code = match.group(1).partition("+")
    return name, code


def dart_min() -> str:
    match = re.search(r"sdk:\s*\^(\d+\.\d+)", read("pubspec.yaml"))
    if not match:
        raise SystemExit("docs_sync: не нашёл ограничение sdk в pubspec.yaml")
    return match.group(1)


def dart_files(folder: str) -> int:
    return len(list((ROOT / folder).rglob("*.dart")))


def declared_tests() -> int:
    pattern = re.compile(r"^\s*(?:test|testWidgets)\s*\(", re.MULTILINE)
    return sum(len(pattern.findall(p.read_text(encoding="utf-8"))) for p in (ROOT / "test").rglob("*.dart"))


def stats_line() -> str:
    return (
        f"Цифры: тестов объявлено {declared_tests()}, "
        f"файлов тестов {dart_files('test')}, "
        f"файлов в lib/screens {dart_files('lib/screens')}, "
        f"в lib/services {dart_files('lib/services')}, "
        f"в lib/widgets {dart_files('lib/widgets')}."
    )


def rules() -> list[tuple[str, str, str, int]]:
    """(файл, регулярка, замена, сколько вхождений обязано быть)."""
    fv = flutter_version()
    dv = dart_min()
    version, code = pubspec_version()
    stats = stats_line()
    return [
        # README: бейджи и таблица стека.
        ("README.md", r"Flutter-\d+\.\d+\.\d+", f"Flutter-{fv}", 1),
        ("README.md", r'alt="Flutter \d+\.\d+\.\d+"', f'alt="Flutter {fv}"', 1),
        ("README.md", r"\| UI \| Flutter \d+\.\d+\.\d+,", f"| UI | Flutter {fv},", 1),
        ("README.md", r"Dart-\d+\.\d+%2B", f"Dart-{dv}%2B", 1),
        ("README.md", r'alt="Dart \d+\.\d+\+"', f'alt="Dart {dv}+"', 1),
        ("README.md", r"^Цифры: .*$", stats, 1),
        # Архитектура: та же строка цифр.
        ("docs/ARCHITECTURE.md", r"^Цифры: .*$", stats, 1),
        # Состояние тестов: версия CI и цифры.
        ("docs/TESTS.md", r"Flutter \*\*\d+\.\d+\.\d+\*\*", f"Flutter **{fv}**", 1),
        ("docs/TESTS.md", r"^Цифры: .*$", stats, 1),
        # В MAINTENANCE строка живёт внутри пункта списка, отступ сохраняем.
        ("docs/MAINTENANCE.md", r"^(\s*)Цифры: .*$", lambda m: m.group(1) + stats, 1),
        # Сборка и релиз.
        ("docs/BUILD.md", r"\| Flutter \| \d+\.\d+\.\d+", f"| Flutter | {fv}", 1),
        ("docs/RELEASE.md", r"Flutter зафиксирован на `\d+\.\d+\.\d+`", f"Flutter зафиксирован на `{fv}`", 1),
        # Инструкция по F-Droid.
        ("docs/publishing-fdroid.md", r"Flutter \d+\.\d+\.\d+", f"Flutter {fv}", 1),
        ("docs/publishing-fdroid.md", r"release\.yml` \(\d+\.\d+\.\d+\)", f"release.yml` ({fv})", 1),
        # Рецепт F-Droid обязан указывать на версию из pubspec: по ней
        # `fdroid checkupdates` решает, есть ли обновление.
        ("fdroid/metadata/com.wetcorp.agysha.yml", r"^  - versionName: .*$", f"  - versionName: {version}", 1),
        ("fdroid/metadata/com.wetcorp.agysha.yml", r"^    versionCode: .*$", f"    versionCode: {code}", 1),
        ("fdroid/metadata/com.wetcorp.agysha.yml", r"^CurrentVersion: .*$", f"CurrentVersion: {version}", 1),
        (
            "fdroid/metadata/com.wetcorp.agysha.yml",
            r"^CurrentVersionCode: .*$",
            f"CurrentVersionCode: {code}",
            1,
        ),
    ]


def tag_sha() -> str | None:
    """Коммит тега текущей версии, если тег есть в клоне.

    В CI `actions/checkout` часто без тегов — тогда проверять не с чем.
    Локально тег есть, и расхождение значит, что F-Droid соберёт не тот код.
    """
    import subprocess

    version, code = pubspec_version()
    try:
        return subprocess.run(
            ["git", "rev-parse", "--verify", f"refs/tags/v{version}+{code}"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return None


def recipe_sha() -> str | None:
    """Коммит, на который должен ссылаться рецепт F-Droid.

    Ship делает два коммита: релизный и служебный «fdroid: рецепт на …».
    Тег встаёт на второй, а рецепт обязан указывать на первый — в нём
    версия и changelog. Иначе рецепт ссылался бы на коммит, в котором его
    самого ещё нет (самоссылка невозможна).
    """
    import subprocess

    sha = tag_sha()
    if not sha:
        return None
    try:
        subject = subprocess.run(
            ["git", "show", "-s", "--format=%s", sha],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
        if subject.startswith("fdroid:"):
            return subprocess.run(
                ["git", "rev-parse", f"{sha}^"],
                cwd=ROOT,
                capture_output=True,
                text=True,
                check=True,
            ).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return sha
    return sha


def check_recipe_commit() -> str | None:
    sha = recipe_sha()
    if not sha:
        return None
    match = re.search(r"^\s+commit:\s*(\S+)$", read("fdroid/metadata/com.wetcorp.agysha.yml"), re.MULTILINE)
    if not match:
        return "fdroid/metadata/com.wetcorp.agysha.yml: нет поля commit:"
    if match.group(1) != sha:
        return (
            "fdroid/metadata/com.wetcorp.agysha.yml: commit: указывает на "
            f"{match.group(1)[:12]}, а тег — на {sha[:12]}"
        )
    return None


def main() -> int:
    apply = "--write" in sys.argv[1:]
    changed: list[tuple[str, str, str]] = []
    problems: list[str] = []

    for path, pattern, replacement, expected in rules():
        text = read(path)
        if callable(replacement):
            new_text, count = re.subn(pattern, replacement, text, flags=re.MULTILINE)
        else:
            new_text, count = re.subn(pattern, lambda _m: replacement, text, flags=re.MULTILINE)
        if count != expected:
            problems.append(
                f"{path}: шаблон {pattern!r} найден {count} раз вместо {expected} — "
                "документ правили мимо скрипта"
            )
            continue
        if new_text != text:
            changed.append((path, text, new_text))
            if apply:
                write(path, new_text)

    sha = recipe_sha()
    if sha:
        path = "fdroid/metadata/com.wetcorp.agysha.yml"
        text = read(path)
        new_text, count = re.subn(r"^(\s+commit:\s*)\S+$", rf"\g<1>{sha}", text, flags=re.MULTILINE)
        if count == 1 and new_text != text:
            changed.append((path, text, new_text))
            if apply:
                write(path, new_text)

    for path, old, new in changed:
        old_lines, new_lines = old.splitlines(), new.splitlines()
        for index, old_line in enumerate(old_lines):
            new_line = new_lines[index] if index < len(new_lines) else ""
            if old_line != new_line:
                print(f"{path}:\n  - {old_line}\n  + {new_line}")

    # Коммит в рецепте F-Droid — предупреждение, а не провал: сразу после
    # релиза ship бампит версию и ставит тег, рецепт по определению отстаёт
    # до следующей подачи. Молчать об этом нельзя — F-Droid соберёт не тот
    # код, — но и валить локальную проверку после каждого релиза незачем.
    recipe_note = check_recipe_commit()
    if recipe_note:
        print(f"docs_sync: внимание: {recipe_note}", file=sys.stderr)

    if problems:
        for problem in problems:
            print(f"docs_sync: {problem}", file=sys.stderr)
        return 2

    if changed and not apply:
        print("\nДокументация разошлась с кодом. Обновите: python3 tool/docs_sync.py --write")
        return 1

    if apply:
        print(f"Обновлено файлов: {len({p for p, _, _ in changed})}")
    else:
        print("Документация совпадает с кодом.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
