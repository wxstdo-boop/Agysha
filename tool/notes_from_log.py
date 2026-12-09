#!/usr/bin/env python3
"""Turn `git log --pretty=format:'%s%x1f%b%x1e'` output into note lines.

Один commit — один пункт. Главный путь — блок `Notes:` в теле коммита: автор
сам пишет фразу для человека, и заметка не превращается в пересказ заголовка
для разработчика. Строки такого блока печатаются с `= ` — release_notes.sh
берёт их как готовый текст и не чистит по правилам заголовков.

Если блока нет, пунктом становится заголовок коммита, а проза первого абзаца
тела — подробностью. Тело-список отбрасывается: это разбор правки, а не
подпись к заголовку. Markdown-шум (заголовки, таблицы, блоки кода, линии)
и пустые строки тоже не нужны.

Файл, а не heredoc внутри ship.yml: так проще тестировать и YAML остаётся
валидным.
"""

import re
import sys

TRAILERS = ("co-authored-by:", "signed-off-by:", "reviewed-by:", "change-id:",
            "cherry picked from", "on behalf of")

# Блок готовых фраз для «Что нового». Пишется в теле коммита:
#
#     Notes:
#     - У ярлыка Ады новый значок: искра на белой подложке.
#     - Чат Ады открывается поверх блокировки экрана.
#
# Английское имя оставлено основным (так пишут коммиты в репозитории), русские
# варианты — чтобы правило не приходилось держать в голове.
NOTES_MARKERS = ("notes:", "note:", "заметка:", "заметки:", "что нового:")

# Служебные правки: инструменты сборки, заметки о релизах, проверки на сервере.
# Пользователь их не видит, а в «Что нового» они превращаются в пункт ни о чём.
SERVICE_WORDS = ("патчноут", "заметк", "changelog", "release note", "workflow",
                   "ship.yml", "ci:", "fdroid", "[skip ship]", "[skip release]")


def notes_of(body):
    """Готовые фразы из блока `Notes:` в теле коммита.

    Возвращает список строк: и то, что стоит на строке с пометкой, и пункты
    под ней — до первой пустой строки. Обрывки, трейлеры и пустые маркеры
    отбрасываются.
    """
    lines = body.splitlines()
    out = []
    started = False
    for line in lines:
        stripped = line.strip()
        low = stripped.lower()
        if not started:
            marker = next((m for m in NOTES_MARKERS if low.startswith(m)), "")
            if not marker:
                continue
            started = True
            tail = stripped[len(marker):].strip()
            if tail:
                out.append(tail)
            continue
        if not stripped:
            if out:
                break
            continue
        if low.startswith(NOTES_MARKERS) or low.startswith(TRAILERS):
            continue
        item = re.sub(r"^(?:[-*•]|\d+[.)])\s+", "", stripped).strip()
        if item:
            out.append(item)
    return out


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
        # Готовые фразы автора важнее заголовка: заголовок живёт для
        # разработчика («fix(ada): плитка берёт единый R.drawable»), а в
        # заметке нужна фраза для человека. Блок Notes: пишет сам автор,
        # и такой пункт уже не чистят по правилам заголовков.
        notes = notes_of(body)
        if notes:
            printed += 1
            for note in notes:
                print("= " + note)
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
