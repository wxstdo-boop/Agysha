#!/usr/bin/env bash
# Фильтр заметок релиза.
#
# На вход — строки вида «- <заголовок коммита>» (их печатает
# `git log --no-merges --pretty=format:'- %s'`). На выход — только те, что
# интересны пользователю.
#
# Зачем: заметки релиза и fastlane-changelog собираются из заголовков коммитов,
# и служебные коммиты («F-Droid: рецепт на тег…», «docs(maintenance): …», «ship: …»)
# утекали в «Что нового» на GitHub и в F-Droid. Пользователь видел внутреннюю
# кухню вместо изменений приложения.
#
# Правило простое: отбрасываем строки с префиксом Conventional Commits из
# служебного набора (docs/chore/ci/style/test/build/refactor) и наши
# локальные префиксы (F-Droid/fdroid/ship/release/Документация/Переименование).
# Всё остальное — пользовательское («Полировка…», «Питание: …», «feat…»).
#
# Два режима:
#   без флагов  — плоский список для fastlane-changelog (F-Droid режет его по
#                 500 символам, поэтому ни заголовков, ни подписей);
#   --sections  — тело GitHub-релиза: короткий человеческий ввод, пункты по
#                 блокам «Новое / Плавнее / Починили» и подпись. Заголовки без
#                 `#`, чтобы текст не выглядел мусором, если его отдадут
#                 fastlane.
#
# Скрипт намеренно всегда завершается успешно: пустой поток — не ошибка, а
# повод для вызывающей стороны подставить запасной текст.
set -uo pipefail

# Служебные префиксы, плюс отдельно вычищаем зависимости: строки dependabot
# и «Bump x from a to b» — это не изменения приложения, и в заметках они
# выглядели как мусор из чужого бота.
# Символы $ в коде Python входят в регулярные выражения.
# shellcheck disable=SC2016
grep -vE '^- (F-Droid|fdroid|ship|release|Документация|Переименование|docs|chore|ci|style|test|build|refactor|deps)(\([^)]*\))?(:|$)' \
  | grep -vE '^- (fix|feat|perf|improve|polish)\((fdroid|ship|release|docs|ci|chore|style|test|build|refactor)\)!?:' \
  | grep -viE 'dependabot|^- bump[ (:]|^- bump$' \
  | python3 -c '
import re, sys

SECTIONS = "--sections" in sys.argv[1:]

# Темы для эмодзи. Порядок важен: первое совпадение выигрывает, поэтому
# узкие темы идут выше общих. Короткие ключи сверяем по границе слова:
# иначе «ии» находилось внутри «зажатии» и пункт про сплэш получал 🍑.
EMOJI_RULES = [
    (("сплэш", "splash", "ореол", "аватар", "заставк"), "🎨"),
    (("наклон", "тилт", "3d", "пин", "pin"), "🫧"),
    (("клавиат", "ввод", "букв"), "⌨️"),
    (("поиск", "источник"), "🔎"),
    (("ада", "ии", "провайдер", "ответ"), "🍑"),
    (("будильник", "тест"), "⏰"),
    (("питани", "лимит", "тренд", "приём", "прием"), "🍽️"),
    (("зачёрк", "зачерк", "зачёркиван"), "✍️"),
    (("скролл", "прокрут"), "🌊"),
    (("плавн", "анимац", "отдач"), "🫧"),
    (("баг", "фикс", "исправ", "чиним"), "🛠️"),
]

# Что считаем исправлением, а что — шлифовкой. Остальное попадает в «Новое».
FIX_WORDS = ("баг", "фикс", "исправ", "чиним", "почин", "не работа", "пада",
             "не ставил", "не открыв", "не запус", "не появл", "не груз",
             "лома", "пропада", "зависа", "дёрга", "дерга", "тормоз", "лаг",
             "больше не", "теперь не", "переста")
POLISH_WORDS = ("плавн", "анимац", "отдач", "полиров", "быстрее", "ускор",
                "мягч", "наклон", "тилт", "3d", "перелив", "свечен", "красив",
                "аккурат", "чище", "контраст", "читаем", "тише", "громче")

# Внутренний жаргон, который в заметках читается как тикет из трекера.
JARGON = [
    (r"\bфикс\b", "исправление"),
    (r"\bрегресс\b", "откат"),
    (r"\bрефактор\w*\b", "внутренняя уборка"),
    (r"\bмерж\w*\b", "слияние"),
    (r"\bкоммит\w*\b", "изменения"),
]

# Сокращения из быстрых коммитов: в релизе они читаются как переписка в
# чате, а не как заметка для человека.
SHORTENINGS = [
    (r"\bи т\s?п\b\.?", "и так далее"),
    (r"\bитп\b\.?", "и так далее"),
    (r"\bи т\s?д\b\.?", "и так далее"),
    (r"\bт\s?п\b\.?", "так далее"),
    (r"\bи пр\b\.?", "и прочее"),
    (r"\bт\.е\b\.?", "то есть"),
]

# Код в заметке читается как чужая кухня: «alarms_screen», «SettingsService»,
# «lib/services/update_service.dart». Пользователю такие слова ничего не
# говорят, поэтому имена файлов, классов и ключей вырезаем, а фразу чиним —
# если после чистки от неё ничего не осталось, пункт не печатаем вовсе.
CODEISH = [
    (r"`[^`]*`", " "),
    (r"\b[vV]?\d+\.\d+(?:\.\d+)?(?:\+\d+)?\b", " "),
    (r"(?<![\w.+])\.(?!\d)", " "),
    (r"\b[\w-]*\.[A-Za-z]{2,6}\b", " "),
    (r"\b[a-z][a-z0-9]*(?:_[a-z0-9]+)+\b", " "),
    # Приватные классы с подчёркиванием: «_LogoHalo/_LogoHaloPainter выпилены».
    (r"(?<![\w])_[A-Za-z][A-Za-z0-9]+", " "),
    (r"\b[A-Z][A-Za-z0-9]*(?:Service|Screen|Widget|Sheet|Store|Controller|Provider|"
     r"Notifier|Painter|Card|Test|Model|Helper|Utils)\b", " "),
    (r"\b[a-z]+[A-Z][A-Za-z0-9]*\b", " "),
    # Многосложные имена классов: PressTintBehind, GiftCard3D.
    (r"\b[A-Z][a-z0-9]+(?:[A-Z][a-z0-9]*)+\b", " "),
    # Голые имена виджетов из тела коммита: «тон рисуется внутри Card».
    (r"\b(?:Card|Scaffold|Stack|Row|Column|InkWell|Container|GestureDetector|ListView|Sliver|Future|Stream)\b", " "),
    (r"(?:^|\s)(?:[\w.-]+/){2,}[\w.-]+", " "),
    (r"\b[a-z0-9]+(?:\.[a-z0-9]+){2,}\b", " "),
]

# Служебные строки тела коммита: трейлеры git и пометки ревью. В заметку они
# попадали как подробность — в v1.6.408 под пунктом стояло
# «Co-authored-by: Wetidom <….>», и релиз выглядел сломанным.
META_LINES = re.compile(
    r"^\s*(?:co-authored-by|signed-off-by|reviewed-by|change-id|refs|closes|"
    r"fixes|see also|cherry picked from|on behalf of)\s*:",
    re.I,
)

# Слова, на которых фраза после чистки обрывается: «В  добавлена …» или
# «… теперь работает в». Хвост из них снимаем.
# Латинские слова, которые в заметке уместны: названия продукта, платформ,
# форматов. Всё остальное латинское — след кода.
OK_LATIN = {"agysha", "ada", "android", "ios", "fdroid", "f-droid", "apk",
            "nft", "gps", "ui", "ai", "fps", "sha", "mit", "material", "you",
            "realme", "whatsapp", "telegram", "obtainium", "csv", "pdf",
            "json", "html", "url", "http", "https"}

# Остатки техножаргона: «плитка берёт единый R. drawable», «прогон линта»,
# «allowlist в скане». Такие слова пользователю ничего не объясняют, а пункт
# с ними читается как обрывок чужой переписки — лучше не печатать его вовсе,
# чем выпускать заметку с неграмотной строкой.
TECH_WORDS = ("drawable", "манифест", "kotlin", "flutter", "dart", "gradle",
              "pubspec", "workflow", "воркфлоу", "allowlist", "линт", "lint",
              "юнит", "скрипт", "ветк", "репозитор", "тикет")


def jargon_leak(text):
    """Слово из кода или инструментов сборки, если оно осталось в пункте."""
    # Английская заметка (fastlane en-US) целиком из латиницы — это норма, а
    # не остаток кода: правило про жаргон нужно только русскому тексту.
    cyr = len(re.findall(r"[А-Яа-яЁё]", text))
    lat = len(re.findall(r"[A-Za-z]", text))
    if lat > cyr:
        return ""
    low = text.lower()
    for word in TECH_WORDS:
        # Только начало слова: иначе «ветк» находилось внутри «подсветка».
        if re.search(r"(?<![а-яa-z])" + word, low):
            return word
    return ""

DANGLING = ("в", "во", "на", "из", "с", "со", "к", "ко", "по", "для", "от",
            "до", "за", "под", "над", "при", "и", "а", "но", "или", "что",
            "как", "это", "через", "внутри", "без", "про", "между", "около",
            "после", "перед", "также", "—", "-", "–")


def emoji_for(low, section):
    for keys, icon in EMOJI_RULES:
        for key in keys:
            if len(key) <= 4:
                if re.search(r"(?<![а-яa-z0-9])" + re.escape(key), low):
                    return icon
            elif key in low:
                return icon
    return {"new": "✨", "polish": "🫧", "fix": "🛠️"}[section]


def scrub_code(text):
    for pat, rep in CODEISH:
        text = re.sub(pat, rep, text)
    # Пустые и полупустые скобки после вырезанных имён: в v1.6.409 в заметке
    # стояло «наклон только по глубине (, )». Такие скобки убираем целиком.
    text = re.sub(r"\(\s*[,;:—–-]?\s*\)", " ", text)
    text = re.sub(r"\[\s*[,;:—–-]?\s*\]", " ", text)
    text = re.sub(r"«\s*[:;,.—–-]?\s*»", " ", text)
    text = re.sub(r"\s*([,;:])\s*\1+", r"\1", text)
    text = re.sub(r"\s*—\s*—\s*", " — ", text)
    text = re.sub(r"\s*\(\s*", " (", text)
    text = re.sub(r"\s+\)", ")", text)
    # Скобки из одного-двух слов после вырезки имён — мусор: «удалены
    # полностью (/ выпилены)». Живое пояснение в скобках всегда длиннее.
    text = re.sub(r"\s*\(([^()]{0,45})\)",
                  lambda m: "" if len(m.group(1).split()) <= 2 else m.group(0), text)
    text = re.sub(r"\s+/\s+", " и ", text)
    text = re.sub(r"\s+([,.;:!?])", r"\1", text)
    text = re.sub(r"([,;:])(?=[^\s\d])", r"\1 ", text)
    text = re.sub(r"\s{2,}", " ", text).strip(" .,;:—-")
    # «Полировка: …», «Тест: …» — шапка коммита; снимаем её до чистки
    # хвостов, иначе связка «и» остаётся в начале пункта.
    text = re.sub(r"^(полировка|плавность|правки|прочее|тест|фикс)\s*[:—-]\s*",
                  "", text, flags=re.I)
    for _ in range(4):
        head, _, tail = text.rpartition(" ")
        if tail.lower() in DANGLING:
            text = head.strip(" .,;:—-")
        else:
            break
    # Обрубок после чистки («И больше не дёргают фон») начинается со связки —
    # снимаем её с начала так же, как с конца.
    for _ in range(4):
        head, _, rest = text.partition(" ")
        if head.lower() in DANGLING:
            text = rest.strip(" .,;:—-")
        else:
            break
    return text


def humanize(text):
    text = scrub_code(text)
    for pat, rep in JARGON + SHORTENINGS:
        text = re.sub(pat, rep, text, flags=re.I)
    # «Тема: деталь» из заголовка коммита читается как предложение только с
    # тире — двоеточие оставляло ощущение списка из changelog.
    # «Полировка — …», «Плавность — …»: в коммитах это шапка раздела, в
    # заметке — просто лишнее слово перед сутью.
    text = re.sub(r"^(полировка|плавность|правки|прочее)\s*[:—-]\s*", "",
                  text, flags=re.I)
    m = re.match(r"^([^:]{3,60}):\s+(.+)$", text)
    if m:
        head, tail = m.group(1), m.group(2)
        if not head.lower().startswith(("http", "https")):
            text = head + " — " + tail
    # Пунктуация: запятая не липнет к слову, но и не отрывается от него
    # лишним пробелом. Раньше «Скролл , поле ввода» и «плавнo.Сразу»
    # приезжали прямо в релиз — это читалось как неграмотная спешка.
    text = re.sub(r"\s+([,.;:!?])", r"\1", text)
    text = re.sub(r"([,;:])(?=[^\s\d])", r"\1 ", text)
    text = re.sub(r"(?<!\d)\.(?=[А-Яа-яA-Za-z])", ". ", text)
    text = re.sub(r"\s{2,}", " ", text)
    text = text.strip(" .")
    if text:
        text = text[0].upper() + text[1:]
    return text

def clean_detail(raw, own_text=""):
    """Подробность под пунктом: только законченные человеческие фразы.

    Тело коммита — не готовый текст. Там бывают трейлеры git, склеенные
    обрубки после вырезанных имён и фразы, оборванные на середине. Раньше
    из такого тела брали первые 300 знаков и ставили многоточие — в
    v1.6.409 и v1.6.406 заметка кончалась «…» посреди перечисления.
    Теперь берём только целые предложения, по одному-два, и лучше
    оставим пункт коротким, чем покажем обрубок.
    """
    text = scrub_code(raw)
    if not text:
        return ""
    pieces = re.split(r"(?<=[.!?])\s+", text)
    own = norm(own_text)
    out = []
    total = 0
    for piece in pieces:
        piece = re.sub(r"\s{2,}", " ", piece).strip()
        if not piece:
            continue
        # Трейлер внутри строки: «… Co-authored-by: …».
        if META_LINES.search(piece) or re.search(
                r"(?:^|\s)(?:co-authored-by|signed-off-by|@users|noreply)", piece, re.I):
            continue
        # Обрывок начинается со строчной буквы — значит, начало фразы
        # потерялось при чистке имён.
        if not piece[0].isupper():
            continue
        # Незаконченная фраза: «… наклон только по глубине» без точки.
        if piece[-1] not in ".!?":
            continue
        if len(piece.split()) < 4:
            continue
        if len(piece) > 320:
            continue
        if "<" in piece or ">" in piece:
            continue
        if "…" in piece or "..." in piece:
            continue
        # Латиница в подробности — почти всегда остаток имени класса или
        # файла («свою Material с clip»). Такое предложение в заметку не
        # отдаём: лучше пункт без пояснения, чем фраза без смысла.
        for word in re.findall(r"[A-Za-z][A-Za-z0-9]+", piece):
            if word.lower() not in OK_LATIN:
                break
        else:
            word = None
        if word is not None:
            continue
        key = norm(piece)
        if key == own or key in seen_sentences:
            continue
        # Точка с запятой — тоже граница фразы: «удалены полностью; кайма
        # осталась» в заметке читалось как одна длинная строка.
        halves = [h.strip() for h in piece.split(";") if h.strip()]
        halves = [h[:-1].rstrip() + "." if h.endswith(";") else h for h in halves]
        halves = [h if h[-1] in ".!?" else h + "." for h in halves]
        halves = [h[0].upper() + h[1:] for h in halves]
        for half in halves:
            if out and total + len(half) + 1 > 320:
                break
            out.append(half)
            seen_sentences.add(norm(half))
            total += len(half) + 1
            if len(out) >= 2:
                break
        if len(out) >= 2:
            break
    return " ".join(out)


def norm(text):
    """Ключ повтора: буквы и цифры через один пробел.

    Знаки, тире и лишние пробелы выкидываем целиком, иначе «декор — идёт»
    и «декор: идёт» давали разные ключи и пункт печатался дважды.
    """
    low = text.lower().replace("ё", "е")
    return re.sub(r"\s+", " ", re.sub(r"[^а-яa-z0-9]+", " ", low)).strip()


def section_of(low):
    if any(k in low for k in FIX_WORDS):
        return "fix"
    if any(k in low for k in POLISH_WORDS):
        return "polish"
    return "new"

SECTION_EMOJI = {"new": "✨", "polish": "🫧", "fix": "🛠️"}
buckets = {"new": [], "polish": [], "fix": []}
order = []
seen = set()
seen_sentences = set()

# Пункт, к которому цепляются подробности из тела коммита. Без него заметка
# релиза из одного коммита оставалась ОДНОЙ строкой на весь выпуск:
# заголовок в полфразы, а всё человеческое («что было не так») лежало в теле
# и до читателя не доезжало.
last_item = None

def parts_of(text):
    """Один заголовок коммита часто перечисляет несколько правок через «;».

    В релизе это читалось как пункт-простыня, а после обрезки — половина
    работы пропадала. Такие перечисления делим на отдельные пункты.
    Одиночную «;» внутри обычной фразы не трогаем: делим только когда
    частей две и больше и каждая из них — самостоятельная фраза.
    """
    if ";" not in text:
        return [text]
    pieces = [p.strip() for p in text.split(";")]
    substantial = [p for p in pieces if len(p) >= 12]
    if len(substantial) < 2:
        return [text]
    return [p for p in pieces if p]


def add_item(raw_text, curated=False):
    text = raw_text.strip()
    if not text:
        return
    # Тело коммита бывает и служебным («Подробности ниже:»), и слишком
    # длинным для заметки: такие строки в релиз не отдаём.
    if len(text) < 6 or text.endswith(":"):
        return
    cap = 200 if SECTIONS else 140
    if len(text) > cap:
        cut = text[:cap]
        text = cut.rsplit(" ", 1)[0].rstrip(",;:—-") + "…"
    elif text.endswith((",", ";")):
        # Перенесённый пункт тела приходит без второй половины: висящая
        # запятая выдаёт обрубок, лучше честное многоточие.
        text = text[:-1].rstrip() + "…"
    text = text[0].upper() + text[1:]
    if curated and text[-1] not in ".!?":
        text += "."
    low = text.lower()
    section = section_of(low)
    # Значок сначала по теме, а если темы не узнали — по разделу, чтобы пункт
    # внутри «Плавнее» не начинался со звёздочки из «Нового».
    # В режиме разделов значок у каждого пункта один на раздел: пестрая
    # радуга «🎨 🍑 ⏰» внутри одной группы читалась как случайный набор.
    emoji = SECTION_EMOJI[section] if SECTIONS else emoji_for(low, section)
    # Повтор ловим по нормализованному тексту: один и тот же пункт приходит
    # из заголовка и из тела, иногда с другим эмодзи — раньше такой повтор
    # проходил, потому что сравнение шло по готовой строке с значком.
    key = norm(text)
    if key in seen or len(key) < 6:
        return
    # Готовая фраза из Notes: — уже текст для человека. Чистка заголовков
    # (кавычки, «;», точка в конце) её только испортит: правки — только
    # лишние пробелы.
    human = text if curated else humanize(text)
    if curated:
        human = re.sub(r"\s{2,}", " ", human).strip()
    # Заголовок коммита — речь для разработчика: в нём живут имена файлов,
    # классы и названия инструментов. В заметке такая строка читается как
    # опечатка, поэтому пункт с остатком жаргона не печатаем, а в лог CI
    # пишем предупреждение — автор увидит, что забыл блок Notes:. Проверяем
    # ПОСЛЕ чистки: имена файлов и версий к этому моменту уже вырезаны, и
    # «alarms_screen больше не дёргают фон» остаётся годным пунктом.
    leak = jargon_leak(human)
    if leak:
        print("::warning::Пункт заметки пропущен (жаргон «" + leak + "»): "
              + human, file=sys.stderr)
        return
    seen.add(key)
    order.append((emoji, text))
    # После вырезания имён от пункта иногда остаётся два слова («Тест»,
    # «Экран:»): такое в заметке читается хуже, чем отсутствие строки.
    if len(human.split()) < 3:
        return
    item = {"emoji": emoji, "text": human, "detail": ""}
    buckets[section].append(item)
    global last_item
    last_item = item

for raw in sys.stdin:
    line = raw.rstrip("\n")
    # «= …» — готовая фраза из блока Notes: в теле коммита (её печатает
    # tool/notes_from_log.py). Автор уже написал её для человека: не режем
    # префиксы и не переставляем слова, только проверяем на жаргон.
    if line.startswith("= "):
        note = line[2:].strip()
        # Служебные пометки не должны попадать в текст для человека.
        if re.search(r"\[skip (?:ship|release|ci)\]", note, re.I):
            continue
        # Автор мог уже поставить эмодзи; свой значок добавит add_item.
        note = re.sub(
            r"^[\U0001F000-\U0001FAFF\u2190-\u2BFF\uFE0F\u200D]+\s*",
            "", note,
        )
        add_item(note, curated=True)
        continue
    # Строка с отступом — подробности предыдущего пункта: то, что автор
    # коммита написал в теле («было так, стало так»). Приклеиваем к пункту,
    # а не печатаем отдельной строкой и не выбрасываем.
    if SECTIONS and line[:1] in (" ", "\t") and line.strip():
        if last_item is not None:
            piece = scrub_code(line.strip())
            # Тело коммита — тоже текст для человека: без имён классов.
            if len(piece.split()) >= 3:
                last_item["detail"] = (last_item["detail"] + " " + piece).strip()
        continue
    # Перенос строки длинного пункта из changelog — не заголовок коммита,
    # отдаём как есть, иначе хвост пункта теряется. В режиме разделов тело
    # коммита приходит сырым: его прозу и заголовки не печатаем, берём только
    # готовые пункты «- …».
    if not line.startswith("- "):
        if not SECTIONS:
            print(line)
        continue
    # Срезаем Conventional Commits во всех видах, включая breaking-варианты:
    # `fix(strike)!:`, `feat!:`, `feat(scope)!:`. Раньше шаблон ждал двоеточие
    # сразу после скобки, а `!` его сдвигал — префикс не снимался, и в «Что
    # нового» попадала техническая строка «Fix(strike)! — …».
    text = re.sub(r"^(fix|feat|perf|improve|polish)(\([^)]*\))?!?:\s*", "",
                  line[2:], flags=re.I).strip()
    # Сквош-мёрдж приносит заголовок «Отдача карточек (#79)» или вовсе
    # «lemon/noise mask (#78)» — номер PR и имя ветки читателю не нужны.
    text = re.sub(r"\s*\(#\d+\)\s*$", "", text)
    text = re.sub(r"^[\w.-]+/[\w.-]+\s+", "", text)
    # Свой эмодзи-маркер ставим сами: если пункт пришёл с готовым значком
    # (старый changelog, повторный прогон), второй значок в начале читался
    # бы как «🫧 🫧 текст».
    text = re.sub(r"^[\U0001F000-\U0001FAFF\u2190-\u2BFF\uFE0F\u200D]+\s*",
                  "", text).strip()
    if not text:
        continue
    # Перечисление через «;» даёт отдельные пункты: иначе одна строка на
    # всю сборку и половина работы теряется при обрезке.
    for piece in parts_of(text):
        add_item(piece)

if not SECTIONS:
    # Порядок — как в истории: fastlane-заметки читают сверху вниз, и
    # перестановка сломала бы привычный ход «сначала главное».
    for emoji, text in order:
        print("- " + emoji + " " + text)
    raise SystemExit(0)

# Длинный список из десяти строк в релизе не читают. Держим по шесть пунктов
# на раздел: этого хватает, чтобы показать работу, и не превращает заметку в
# простыню.
LIMIT_PER_SECTION = 6
for key in ("new", "polish", "fix"):
    buckets[key] = buckets[key][:LIMIT_PER_SECTION]

total = sum(len(v) for v in buckets.values())
if total == 0:
    raise SystemExit(0)

TITLES = {
    "new": "✨ Новое",
    "polish": "🫧 Плавнее и приятнее",
    "fix": "🛠️ Починили",
}
for key in ("new", "polish", "fix"):
    items = buckets[key]
    if not items:
        continue
    print("**" + TITLES[key] + "**")
    for item in items:
        # Пункт — одна законченная фраза. Подробность из тела коммита почти
        # всегда пересказывает проблему («новость приходит не всегда») или
        # повторяет заголовок другими словами, поэтому в заметку не идёт.
        print("- " + item["emoji"] + " " + item["text"])
    print("")

' "$@" || true
