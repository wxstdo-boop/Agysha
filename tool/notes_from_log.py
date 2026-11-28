#!/usr/bin/env python3
"""Turn `git log --pretty=format:'%s%x1f%b%x1e'` output into note lines.

One record per commit: subject becomes a bullet, prose of the body becomes
its detail. A body that is a bullet list is dropped: its items are a review
of the change, not a caption for the subject, and gluing them to the last
bullet put unrelated words under the wrong line. Markdown noise (headings, tables, fences, rules) and
empty lines are dropped — tool/release_notes.sh does the rest of the
humanising. Kept as a file rather than an inline heredoc so ship.yml stays
valid YAML.
"""

import sys

TRAILERS = ("co-authored-by:", "signed-off-by:", "reviewed-by:", "change-id:",
            "cherry picked from", "on behalf of")

# Служебные правки: инструменты сборки, заметки о релизах, проверки на сервере.
# Пользователь их не видит, а в «Что нового» они превращаются в пункт ни о чём.
SERVICE_WORDS = ("патчноут", "заметк", "changelog", "release note", "workflow",
                 "ship.yml", "ci:")


def main() -> int:
    raw = sys.stdin.read()
    skipped = []
    printed = 0
    for record in raw.split("\x1e"):
        record = record.strip("\n")
        if not record.strip():
            continue
        subject, _, body = record.partition("\x1f")
        subject = subject.strip()
        # «checkpoint: before …» и «release: v1.6.410+45486» — служебные
        # заголовки рабочей ветки, читателю они ничего не говорят.
        low = subject.lower()
        if not subject or low.startswith(("checkpoint", "release:", "wip", "revert \"")):
            continue
        if any(word in low for word in SERVICE_WORDS):
            # Служебный заголовок пропускаем, но помним: если других не
            # осталось, лучше показать его, чем выпустить заметку без единого
            # пункта — тогда ship.yml подставляет «Обновление и мелкие
            # улучшения», и релиз снова выглядит шаблоном.
            skipped.append(subject)
            continue
        printed += 1
        print("- " + subject)
        # Только первый абзац тела: остальные — обычно разбор по пунктам,
        # и в заметке они превращаются в простыню на четыреста слов.
        first = body.split("\n\n", 1)[0]
        prose = []
        in_bullet = False
        for raw_line in first.splitlines():
            indented = raw_line[:1] in (" ", "\t")
            line = raw_line.strip()
            if not line or line.startswith(("#", "|", "```", "---")):
                continue
            # «checkpoint: …» — служебная метка рабочей ветки.
            if line.lower().startswith("checkpoint:"):
                continue
            # Трейлеры git и подпись агента в заметку не идут: в v1.6.408
            # под пунктом стояло «Co-authored-by: Wetidom <…>».
            if line.lower().startswith(TRAILERS):
                continue
            # Тело-список — это разбор по пунктам, а не пояснение к заголовку.
            # Раньше его склеивали в одну прозу и приклеивали к последнему
            # пункту, и заметка v1.6.406 рассказывала про шумоподавление под
            # строкой про уголок. Список пропускаем целиком: заголовок сам
            # говорит, что поменялось, а чужая подробность только путает.
            if line[:2] in ("- ", "* "):
                in_bullet = True
                continue
            # Продолжение пункта списка переносится по 72 столбцам: такие
            # строки принадлежат списку, а не прозе.
            if in_bullet and indented:
                continue
            in_bullet = False
            prose.append(line)
        text = " ".join(prose).strip()
        if text:
            print("  " + text)
    if printed == 0 and skipped:
        print("- " + skipped[0])
    return 0


if __name__ == "__main__":
    sys.exit(main())
