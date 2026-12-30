#!/usr/bin/env python3
"""Проверка текста релиза: заметки должны быть человеческими и не повторяться.

Скрипт стоит на двух местах: в `ship.yml` перед публикацией (плохие заметки
не выходят в свет) и в ночном обходе живых релизов. Правила — те же, что
записаны в docs/MAINTENANCE.md, поэтому проверка и правило не расходятся.

    python3 tool/check_notes.py notes.txt
    python3 tool/check_notes.py notes.txt --history old1.md --history old2.md
"""

import argparse
import re
import sys

# Шаблонные фразы, которые уже один раз попали в релизы и больше не должны.
BANNED_PHRASES = (
    "обновление и мелкие улучшения",
    "свежая сборка",
    "спасибо, что ты с нами",
    "здесь ничего нового",
    "что появилось в этой сборке",
    "ниже по делу",
    # Общая подпись, которая раньше стояла в конце каждой сборки: один и тот
    # же хвост в двадцати релизах подряд — тоже шаблон.
    "ставится поверх: данные, вход и настройки остаются на месте",
)

# Служебные хвосты правок: в релиз они не едут.
BANNED_MARKERS = (
    "co-authored-by",
    "signed-off-by",
    "change-id",
    "reviewed-by",
    "cherry picked from",
    "checkpoint:",
    "release:",
)

# Номера правок и имена ветвей — внутренняя кухня.
BANNED_PATTERNS = (
    (re.compile(r"\(#\d+\)"), "номер правки в скобках"),
    (re.compile(r"\b(lemon|fix|wt|backup)/[a-z0-9._-]+"), "имя ветки"),
    (re.compile(r"\.\.\.\s*$"), "обрезанная фраза"),
)

SECTION_EMOJI = {
    "✨": "✨",
    "🫧": "🫧",
    "🛠️": "🛠️",
}

# Латиница и названия инструментов, которые в заметке читаются как обрывок
# чужой переписки: «Плитка берёт единый R. drawable», «прогон линта», «allowlist
# в скане». Пользователю они не объясняют ничего, поэтому такие пункты не
# должны выходить в релиз.
TECH_WORDS = ("drawable", "манифест", "kotlin", "flutter", "dart", "gradle",
              "pubspec", "workflow", "воркфлоу", "allowlist", "линт", "lint",
              "юнит", "скрипт", "ветк", "репозитор", "тикет")

MIN_BULLET = 25
MAX_BULLET = 200
MIN_LEAD = 30
MAX_LEAD = 220


def norm(text: str) -> str:
    low = text.lower().replace("ё", "е")
    return re.sub(r"\s+", " ", re.sub(r"[^а-яa-z0-9]+", " ", low)).strip()


def split_body(body: str):
    """Возвращает (вступление, [(эмодзи раздела, текст пункта), ...])."""
    lines = [l.rstrip() for l in body.splitlines()]
    lead = ""
    bullets = []
    for line in lines:
        stripped = line.strip()
        if not stripped or stripped.startswith("#") or stripped.startswith("|"):
            continue
        if stripped.startswith("**") or stripped.startswith("- "):
            break
        if not lead:
            lead = stripped
    section = ""
    for line in lines:
        stripped = line.strip()
        if stripped.startswith("**") and stripped.endswith("**"):
            section = stripped.strip("*").split()[0] if stripped.strip("*") else ""
            continue
        if stripped.startswith("- "):
            bullets.append((section, stripped[2:].strip()))
    return lead, bullets


def strip_emoji(text: str) -> str:
    return text.lstrip("✨🫧🛠️ ").strip()


def jargon_leak(text: str) -> str:
    """Слово из кода или инструментов сборки, оставшееся в тексте."""
    low = text.lower()
    for word in TECH_WORDS:
        # Только начало слова: иначе «ветк» находилось внутри «подсветка».
        if re.search(r"(?<![а-яa-z])" + word, low):
            return word
    return ""


def check(body: str, history, name="заметки"):
    problems = []
    low = body.lower()
    for phrase in BANNED_PHRASES:
        if phrase in low:
            problems.append(f"шаблонная фраза «{phrase}»")
    for marker in BANNED_MARKERS:
        if marker in low:
            problems.append(f"служебный хвост «{marker}»")
    for pattern, what in BANNED_PATTERNS:
        if pattern.search(body):
            problems.append(f"в тексте {what}")

    lead, bullets = split_body(body)
    if not bullets:
        problems.append("нет ни одного пункта списком")
        return problems

    if lead:
        if len(lead) < MIN_LEAD:
            problems.append(f"вступление короче {MIN_LEAD} символов: «{lead}»")
        if len(lead) > MAX_LEAD:
            problems.append(f"вступление длиннее {MAX_LEAD} символов")
        if not lead.endswith((".", "!", "?", "…")):
            problems.append("вступление не закончено точкой")
        leak = jargon_leak(lead)
        if leak:
            problems.append(f"во вступлении слово из кода «{leak}»: «{lead}»")
        if history:
            for other in history:
                other_lead, _ = split_body(other)
                if other_lead and norm(other_lead) == norm(lead):
                    problems.append("вступление повторяет прошлый релиз")

    seen = {}
    for section, raw in bullets:
        text = strip_emoji(raw)
        if len(text) < MIN_BULLET:
            problems.append(f"пункт слишком короткий: «{text}»")
        if len(text) > MAX_BULLET:
            problems.append(f"пункт длиннее {MAX_BULLET} символов: «{text[:40]}…»")
        if not (text[:1].isupper() or text[:1].isdigit()):
            problems.append(f"пункт начинается не с заглавной: «{text}»")
        if text.endswith((",", ":", ";", "-", "—")):
            problems.append(f"пункт обрывается знаком: «{text}»")
        leak = jargon_leak(text)
        if leak:
            problems.append(f"в пункте осталось слово из кода «{leak}»: «{text}»")
        key = norm(text)
        if key in seen:
            problems.append(f"пункт повторяется внутри релиза: «{text}»")
        seen[key] = True
        if section in SECTION_EMOJI:
            emoji = SECTION_EMOJI[section]
            if not raw.startswith(emoji):
                problems.append(f"у пункта в разделе «{section}» другой значок: «{text}»")
        if history:
            for other in history:
                _, other_bullets = split_body(other)
                for _, other_raw in other_bullets:
                    if norm(strip_emoji(other_raw)) == key:
                        problems.append(f"пункт уже был в прошлом релизе: «{text}»")

    return problems


def check_coverage(body, log):
    """Match every declared change to a published bullet, ignoring decoration."""
    from notes_from_log import notes_of
    published = {norm(strip_emoji(line)) for _, line in split_body(body)[1]}
    problems = []
    for record in log.split("\x1e"):
        subject, _, message = record.strip().partition("\x1f")
        if not subject or subject.lower().startswith(("release:", "fdroid:")):
            continue
        notes = notes_of(message)
        if not notes:
            problems.append(f"нужен блок Notes для правки приложения «{subject}»")
        for note in notes:
            if norm(note) not in published:
                problems.append(f"в релизе пропущен или обрезан пункт «{note}»")
    return problems


def main(argv=None):
    ap = argparse.ArgumentParser(description="Проверка текста релиза")
    ap.add_argument("file", help="файл с текстом релиза")
    ap.add_argument("--history", action="append", default=[],
                    help="текст прошлого релиза (можно несколько раз)")
    ap.add_argument("--history-json",
                    help="JSON ответа GitHub API со списком релизов")
    ap.add_argument("--app-log", help="коммиты приложения для проверки полноты")
    ap.add_argument("--name", default="заметки")
    args = ap.parse_args(argv)

    body = open(args.file, encoding="utf-8").read()
    history = [open(p, encoding="utf-8").read() for p in args.history]
    if args.history_json:
        import json
        try:
            data = json.load(open(args.history_json, encoding="utf-8"))
        except (OSError, ValueError):
            data = []
        own = norm(body)
        for release in data:
            other = release.get("body") or ""
            if norm(other) and norm(other) != own:
                history.append(other)
    problems = check(body, history, args.name)
    if args.app_log:
        with open(args.app_log, encoding="utf-8") as log:
            problems.extend(check_coverage(body, log.read()))
    if problems:
        print(f"Заметки не годятся ({args.name}):", file=sys.stderr)
        for p in problems:
            print(f"  • {p}", file=sys.stderr)
        return 1
    print(f"Заметки в порядке ({args.name})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
