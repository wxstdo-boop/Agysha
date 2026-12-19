// Причёсывание текстов Ады: в чате и в пуше один и тот же грамотный
// текст, без markdown и обрубленных фраз.

/// Русское склонение после числа: 1 задача / 2 задачи / 5 задач.
String pluralRu(int n, String one, String few, String many) {
  final m100 = n % 100;
  if (m100 >= 11 && m100 <= 14) return many;
  switch (n % 10) {
    case 1:
      return one;
    case 2:
    case 3:
    case 4:
      return few;
    default:
      return many;
  }
}

/// Причёсывает текст модели перед отправкой в чат и в пуш:
/// убирает markdown и списки, склеивает переносы, снимает кавычки вокруг
/// всего текста, ставит заглавную букву, закрывает обрубленную фразу и
/// выбрасывает повисший в конце союз/предлог («…и», «…с»).
String polishAdaText(String raw) {
  var s = fixAdaTypos(splitGluedWords(raw.trim()));
  if (s.isEmpty) return s;
  // Готовые заголовки, жирный/курсив, код — в чате это выглядит мусором.
  s = s.replaceAll(RegExp(r'^\s*#{1,6}\s*', multiLine: true), '');
  s = s.replaceAll(RegExp(r'^\s*(?:[-*•·—]|\d+[.)])\s+', multiLine: true), '');
  // replaceAllMapped, а не replaceAll: Dart не раскрывает «$1» сам.
  s = s.replaceAllMapped(RegExp(r'\*{1,3}([^*\n]+)\*{1,3}'), (m) => m[1]!);
  s = s.replaceAllMapped(RegExp(r'_{1,3}([^_\n]+)_{1,3}'), (m) => m[1]!);
  s = s.replaceAllMapped(RegExp(r'`{1,3}([^`\n]*)`{1,3}'), (m) => m[1]!);
  s = s.replaceAll(RegExp(r'\s*\n+\s*'), ' ');
  s = s.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  // Одни звёздочки/скобки без слов — не сообщение.
  if (!RegExp(r'[A-Za-zА-Яа-яЁё0-9]').hasMatch(s)) return '';
  // Подпись «Ада:» и кавычки вокруг всего сообщения.
  s = s.replaceFirst(
    RegExp(r'^(?:Ада|Ada)\s*[:\-—]\s*', caseSensitive: false),
    '',
  );
  s = s.replaceFirst(RegExp(r'^["«“\x27]+'), '');
  s = s.replaceFirst(RegExp(r'["»”\x27]+$'), '');
  // Пробел перед знаком препинания.
  s = s.replaceAllMapped(RegExp(r'\s+([,.!?…;:])'), (m) => m[1]!).trim();
  if (s.isEmpty) return s;
  // Повисший в конце союз/предлог: «…и», «…с», «…чтобы».
  const dangling = {
    'и',
    'а',
    'но',
    'да',
    'или',
    'что',
    'чтобы',
    'как',
    'так',
    'же',
    'ли',
    'не',
    'в',
    'во',
    'на',
    'с',
    'со',
    'к',
    'ко',
    'по',
    'о',
    'об',
    'от',
    'до',
    'за',
    'из',
    'у',
    'при',
    'для',
    'без',
    'про',
    'над',
    'под',
    'между',
    'потому',
    'поэтому',
    'когда',
    'если',
    'чем',
    'это',
  };
  final words = s.split(' ');
  while (words.length > 1 &&
      dangling.contains(
        words.last.replaceAll(RegExp(r'[^\wа-яёА-ЯЁ]'), '').toLowerCase(),
      )) {
    words.removeLast();
  }
  s = words.join(' ').replaceAll(RegExp(r'[\s,;:.\-—]+$'), '');
  if (s.isEmpty) return s;
  final first = s[0];
  if (first.toLowerCase() == first && first.toUpperCase() != first) {
    s = first.toUpperCase() + s.substring(1);
  }
  // Обрубленная моделью фраза без точки.
  if (!RegExp(r'[.!?…)\]»"”]$').hasMatch(s)) s = '$s.';
  return s;
}

/// Ставит заглавную букву в начале ответа и после конца предложения.
///
/// Мелкие модели отдают текст со строчной («готов помочь…») и после точки
/// тоже, поэтому регистр приходится править. Раньше правка шла по КАЖДОМУ
/// дефису и звёздочке: «из-за» превращалось в «из-За», «что-то» — в «что-То»,
/// а слово в *курсиве* — в «*Курсив*». Теперь начало фразы задаёт только
/// настоящий конец предложения, маркер списка в НАЧАЛЕ строки или открывающая
/// кавычка; дефис и разметка внутри строки — часть слова, а не граница.
String fixSentenceCase(String text) {
  final chars = text.runes.toList();
  var startOfSentence = true;
  var atLineStart = true;
  for (var i = 0; i < chars.length; i++) {
    final c = chars[i];
    final ch = String.fromCharCode(c);
    if (ch == '\n') {
      atLineStart = true;
      startOfSentence = true;
      continue;
    }
    if (c <= 0x20) continue; // пробел, табуляция — начало фразы не тратят
    final nextIsSpace = i + 1 >= chars.length || chars[i + 1] <= 0x20;
    // Маркер пункта списка: только в начале строки и только через пробел,
    // иначе «-слово» в начале строки считалось бы пунктом.
    const bulletGlyphs = {'•', '●', '◦', '▪', '‣', '·'};
    final isDashOrStar = ch == '-' || ch == '*' || ch == '—' || ch == '–';
    if (atLineStart && (bulletGlyphs.contains(ch) || isDashOrStar)) {
      if (!isDashOrStar || nextIsSpace) {
        startOfSentence = true;
        atLineStart = false;
        continue;
      }
    }
    atLineStart = false;
    // Кавычки, скобки и цитата не отменяют начало предложения: «Привет».
    if (ch == '"' ||
        ch == '«' ||
        ch == '“' ||
        ch == '>' ||
        ch == '(' ||
        ch == '[') {
      continue;
    }
    // Дефис, звёздочки, подчёркивания и слэш внутри строки — часть слова
    // или разметка: после них фраза НЕ начинается.
    if (ch == '-' ||
        ch == '–' ||
        ch == '—' ||
        ch == '*' ||
        ch == '_' ||
        ch == '`' ||
        ch == '/' ||
        ch == '\\') {
      startOfSentence = false;
      continue;
    }
    final lower =
        (c >= 0x61 && c <= 0x7A) || (c >= 0x430 && c <= 0x44F) || c == 0x451;
    if (startOfSentence && lower) {
      chars[i] = String.fromCharCode(c).toUpperCase().runes.first;
    }
    if (ch == '.' || ch == '!' || ch == '?' || ch == '…') {
      // «т.е.», «т.д.», «в т.ч.» — точка после одиночной буквы не кончает
      // фразу, иначе получалось «т.Е.».
      startOfSentence = !(ch == '.' && _afterSingleLetter(chars, i));
    } else {
      startOfSentence = false;
    }
  }
  return String.fromCharCodes(chars);
}

/// Точка стоит сразу после одиночной буквы («т.», «в.») — это сокращение.
bool _afterSingleLetter(List<int> chars, int dotIndex) {
  if (dotIndex < 1) return false;
  final prev = chars[dotIndex - 1];
  final isLetter =
      (prev >= 0x61 && prev <= 0x7A) ||
      (prev >= 0x41 && prev <= 0x5A) ||
      (prev >= 0x430 && prev <= 0x44F) ||
      (prev >= 0x410 && prev <= 0x44F) ||
      prev == 0x451 ||
      prev == 0x401;
  if (!isLetter) return false;
  if (dotIndex < 2) return true;
  final before = chars[dotIndex - 2];
  final isWordChar =
      (before >= 0x61 && before <= 0x7A) ||
      (before >= 0x41 && before <= 0x5A) ||
      (before >= 0x430 && before <= 0x44F) ||
      (before >= 0x410 && before <= 0x44F) ||
      before == 0x451 ||
      before == 0x401 ||
      (before >= 0x30 && before <= 0x39);
  return !isWordChar;
}

/// Архаизмы и книжная староречь, на которые срываются маленькие бесплатные
/// модели: «ибо», «дабы», «посему», «весьма». Живая девушка так не говорит,
/// поэтому заменяем на современный синоним — по одному слову, без переделки
/// фразы (иначе можно сломать грамматику).
const Map<String, String> adaArchaisms = {
  'ибо': 'потому что',
  'дабы': 'чтобы',
  'посему': 'поэтому',
  'поелику': 'поскольку',
  'понеже': 'потому что',
  'нежели': 'чем',
  'ежели': 'если',
  'коли': 'если',
  'аки': 'как',
  'яко': 'как',
  'столь': 'так',
  'зело': 'очень',
  'весьма': 'очень',
  'оный': 'тот',
  'оная': 'та',
  'оное': 'то',
  'оные': 'те',
  'оных': 'тех',
  'таковой': 'такой',
  'таковая': 'такая',
  'таковое': 'такое',
  'надлежит': 'нужно',
  'подобает': 'стоит',
  'изволишь': 'хочешь',
  'изволите': 'хотите',
  'доколе': 'пока',
  'дотоле': 'до тех пор',
  'воистину': 'правда',
  'паки': 'снова',
  'вкупе': 'вместе',
  'купно': 'вместе',
  'отнюдь': 'вовсе',
  'всуе': 'зря',
  'тщательно': 'внимательно',
  'надлежащим': 'как надо',
  'упомянутый': 'тот',
  'вышеуказанный': 'тот',
  'нижеследующий': 'следующий',
};

/// Частые опечатки, на которых спотыкаются маленькие бесплатные модели.
/// Это не «литературная правка»: меняем только явные искажения, чтобы не
/// переписывать живую речь Ады. Ключ — как модель пишет, значение — как надо.
const Map<String, String> adaTypos = {
  'сидю': 'сижу',
  'сидиш': 'сидишь',
  'прийду': 'приду',
  'прийдёшь': 'придёшь',
  'прийдет': 'придёт',
  'прийдёт': 'придёт',
  'прийдти': 'прийти',
  'хочю': 'хочу',
  'будующий': 'будущий',
  'будующее': 'будущее',
  'сдесь': 'здесь',
  'сюды': 'сюда',
  'тута': 'тут',
  'здеся': 'здесь',
  'вообщем': 'в общем',
  'вобщем': 'в общем',
  'вобще': 'вообще',
  'вообше': 'вообще',
  'кароче': 'короче',
  'короч': 'короче',
  'щас': 'сейчас',
  'зделать': 'сделать',
  'зделал': 'сделал',
  'зделаю': 'сделаю',
  'зделаешь': 'сделаешь',
  'извени': 'извини',
  'извеняюсь': 'извиняюсь',
  'пожалуста': 'пожалуйста',
  'пожалуйсто': 'пожалуйста',
  'спосибо': 'спасибо',
  'спасиба': 'спасибо',
  'всмысле': 'в смысле',
  'покачто': 'пока что',
  'ихний': 'их',
  'ихняя': 'их',
  'ихнее': 'их',
  'ихние': 'их',
  'ложу': 'кладу',
  'ложишь': 'кладёшь',
  'ложит': 'кладёт',
  'ложат': 'кладут',
  'ложить': 'класть',
  // Украинские формы и «радая»: модель иногда сбивается на суржик.
  // «Радая» — не русское слово; женский род у Ады — «рада».
  'радая': 'рада',
  'радий': 'рад',
  'раді': 'рады',
  'радість': 'радость',
  'дякую': 'спасибо',
  'будь ласка': 'пожалуйста',
  'вибач': 'извини',
  'пробач': 'прости',
  'дуже': 'очень',
  'гарно': 'красиво',
  'кохаю': 'люблю',
  'привіт': 'привет',
  'сьогодні': 'сегодня',
  'вчора': 'вчера',
  'зараз': 'сейчас',
  'звичайно': 'конечно',
  'напевно': 'наверное',
  'можливо': 'возможно',
  'зрозуміло': 'понятно',
  'мабуть': 'наверное',
  'але': 'но',
  'чи': 'или',
  'якщо': 'если',
  'коли': 'когда',
  'тому що': 'потому что',
  'ніж': 'чем',
  'також': 'также',
  'теж': 'тоже',
  'вже': 'уже',
  'ще': 'ещё',
  'лише': 'только',
  'навіть': 'даже',
  'майже': 'почти',
  'зовсім': 'совсем',
  'завжди': 'всегда',
  'ніколи': 'никогда',
  'іноді': 'иногда',
  'рідко': 'редко',
  'повільно': 'медленно',
  'важко': 'тяжело',
  'цікаво': 'интересно',
  'смішно': 'смешно',
  'сумно': 'грустно',
  'мені': 'мне',
  'тобі': 'тебе',
  'мене': 'меня',
  'його': 'его',
  'її': 'её',
  'їх': 'их',
  'цей': 'этот',
  'ця': 'эта',
  'ці': 'эти',
  'який': 'какой',
  'яка': 'какая',
  'яке': 'какое',
  'які': 'какие',
  'чому': 'почему',
  'бо': 'потому что',
  'ні': 'нет',
  'немає': 'нет',
  'можна': 'можно',
  'треба': 'нужно',
  'під': 'под',
  'після': 'после',
  'між': 'между',
  'щаслива': 'счастлива',
  'щасливий': 'счастливый',
  'сумую': 'скучаю',
  'кохана': 'любимая',
  'коханий': 'любимый',
  'люблю тебе': 'люблю тебя',
  'я тебе кохаю': 'я тебя люблю',
  // Ада говорит о себе в женском роде; «я рад» — мужская форма.
  'я рад': 'я рада',
  'очень рад': 'очень рада',
  'так рад': 'так рада',
  'рад тебе': 'рада тебе',
  'рад помочь': 'рада помочь',
  'рад за тебя': 'рада за тебя',
  'рад тебя': 'рада тебя',
  'рад слышать': 'рада слышать',
  'рад видеть': 'рада видеть',
  'рад знакомству': 'рада знакомству',
  'рад встрече': 'рада встрече',
};

/// Меняет слова по карте, сохраняя регистр первой буквы. Границы слова
/// считаем сами: `\b` в Dart-RegExp понимает только латиницу, и «\bибо\b»
/// по-русски не находилось вовсе.
String _replaceWholeWords(String text, Map<String, String> map) {
  if (text.isEmpty) return text;
  var out = text;
  for (final entry in map.entries) {
    final pattern = RegExp(
      '(^|[^\\p{L}\\p{N}])(${RegExp.escape(entry.key)})'
      '(?=\$|[^\\p{L}\\p{N}])',
      caseSensitive: false,
      unicode: true,
    );
    out = out.replaceAllMapped(pattern, (m) {
      final lead = m[1]!;
      final found = m[2]!;
      final replacement = entry.value;
      final startsUpper = found[0].toUpperCase() == found[0];
      if (!startsUpper) return '$lead$replacement';
      return '$lead${replacement[0].toUpperCase()}'
          '${replacement.substring(1)}';
    });
  }
  return out;
}

/// Исправляет частые опечатки Ады («сидю» → «сижу», «прийду» → «приду»).
String fixAdaTypos(String text) => _replaceWholeWords(text, adaTypos);

/// Repairs generated time quantities only when a nearby phrase fixes the
/// case. Isolated «3 дней» can be correct, so never replace it globally.
String fixAdaRussianQuantities(String text) {
  final protected = RegExp(
    r'`+[^`]+`+|«[^»]*»|"[^"\r\n]*"|\[[^\]\n]*\]\([^\)\n]*\)|https?://[^\s]+',
  );
  final quantity = RegExp(
    r'(^|[^А-ЯЁа-яё\w/])'
    r'(через|в течение|на протяжении|не более|не менее|около|после|'
    r'осталось|остается|остаётся|прошло|на)'
    r'([ \t\u00a0]+)([0-9]+)([ \t\u00a0]+)'
    r'(день|дня|дней|час|часа|часов|минуту|минута|минуты|минут|'
    r'неделю|неделя|недели|недель)(?![А-ЯЁа-яё\w-])',
    caseSensitive: false,
  );
  const units = <List<String>>[
    ['день', 'день', 'дня', 'дней'],
    ['час', 'час', 'часа', 'часов'],
    ['минута', 'минуту', 'минуты', 'минут'],
    ['неделя', 'неделю', 'недели', 'недель'],
  ];
  String repair(String prose) => prose.replaceAllMapped(quantity, (m) {
    final digits = m[4]!;
    final lastTwo = int.parse(
      digits.substring(digits.length < 2 ? 0 : digits.length - 2),
    );
    final last = lastTwo % 10;
    final teen = lastTwo >= 11 && lastTwo <= 14;
    final singular = !teen && last == 1;
    final few = !teen && last >= 2 && last <= 4;
    final unit = m[6]!;
    final forms = units.firstWhere((row) => row.contains(unit.toLowerCase()));
    final governing = m[2]!.toLowerCase();
    // «На 2 день» can be an ordinal; never rewrite it as a duration.
    if (governing == 'на' && unit.toLowerCase() != forms[3]) return m[0]!;
    final genitive = const {
      'в течение',
      'на протяжении',
      'не более',
      'не менее',
      'около',
      'после',
    }.contains(governing);
    final nominative = const {
      'осталось',
      'остается',
      'остаётся',
      'прошло',
    }.contains(governing);
    final corrected =
        forms[genitive
            ? (singular ? 2 : 3)
            : (singular ? (nominative ? 0 : 1) : (few ? 2 : 3))];
    final replacement = unit == unit.toUpperCase()
        ? corrected.toUpperCase()
        : unit[0] == unit[0].toUpperCase()
        ? '${corrected[0].toUpperCase()}${corrected.substring(1)}'
        : corrected;
    return '${m[1]}${m[2]}${m[3]}$digits${m[5]}$replacement';
  });

  final out = StringBuffer();
  var start = 0;
  for (final m in protected.allMatches(text)) {
    out.write(repair(text.substring(start, m.start)));
    out.write(m[0]!);
    start = m.end;
  }
  out.write(repair(text.substring(start)));
  return out.toString();
}

/// Заменяет архаизмы и канцелярские слова на живые современные синонимы.
/// Регистр первой буквы сохраняется, слова внутри других слов не трогаются
/// («колибри» остаётся «колибри»).
String modernizeRussian(String text) => _replaceWholeWords(text, adaArchaisms);

/// Перечисление для живого текста: «Уборка», «Стрижка» и «30 объектов».
///
/// Названия задач и привычек подставляем САМИ и в кавычках: модель любит
/// переписывать их по-своему («30 объектов Для Тестов», «Гуляй С BIBINT»),
/// и человек читает искажённые названия своих же дел.
String quotedList(
  List<String> items, {
  String conjunction = 'и',
  int limit = 3,
  String Function(int rest)? more,
}) {
  final clean = items.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  if (clean.isEmpty) return '';
  final shown = clean.take(limit).map((e) => '«$e»').toList();
  final rest = clean.length - shown.length;
  if (rest > 0) {
    final tail = more == null ? 'ещё $rest' : more(rest);
    return '${shown.join(', ')} $conjunction $tail';
  }
  if (shown.length == 1) return shown.first;
  return '${shown.sublist(0, shown.length - 1).join(', ')} '
      '$conjunction ${shown.last}';
}

/// Служебные слова, которые модель любит писать с заглавной внутри фразы
/// («Уборка И Стрижка», «Гуляй С BIBINT»).
const Set<String> adaFunctionWords = {
  'и',
  'с',
  'со',
  'в',
  'во',
  'на',
  'по',
  'за',
  'из',
  'от',
  'до',
  'к',
  'ко',
  'о',
  'об',
  'при',
  'для',
  'а',
  'но',
  'или',
  'что',
  'как',
  'же',
  'ли',
  'не',
  'у',
  'без',
  'про',
  'над',
  'под',
  'между',
  'также',
  'чем',
};

/// Возвращает строчную букву коротким служебным словам ВНУТРИ фразы.
/// Начало предложения (после точки, двоеточия, тире или перевода строки)
/// не трогаем: там заглавная законна.
String lowerStrayCapitals(String text) {
  if (text.isEmpty) return text;
  final wordRe = RegExp(r'[\p{L}]+', unicode: true);
  return text.replaceAllMapped(wordRe, (m) {
    final word = m[0]!;
    final lower = word.toLowerCase();
    if (!adaFunctionWords.contains(lower)) return word;
    if (word == lower) return word;
    var i = m.start - 1;
    while (i >= 0 && (text[i] == ' ' || text[i] == '\u00A0')) {
      i--;
    }
    if (i < 0) return word;
    const sentenceStart = {'.', '!', '?', '…', '\n', ':', '—', '–', '"', '«'};
    if (sentenceStart.contains(text[i])) return word;
    return lower;
  });
}

/// Оборачивает упоминания известных названий в «кавычки» и возвращает их
/// ДОСЛОВНОЕ написание — так, как человек их записал.
String quoteKnownNames(String text, List<String> names) {
  if (text.isEmpty) return text;
  final sorted = names.map((n) => n.trim()).where((n) => n.isNotEmpty).toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  var out = text;
  for (final name in sorted) {
    final pattern = RegExp(
      '(^|[^\\p{L}\\p{N}«])(${RegExp.escape(name)})'
      '(?=\$|[^\\p{L}\\p{N}»])',
      caseSensitive: false,
      unicode: true,
    );
    out = out.replaceAllMapped(pattern, (m) => '${m[1]}«$name»');
  }
  return out;
}

/// Склеенные слова из ответов мелких моделей: «сегодняснова», «всёравно».
///
/// Разделяем ТОЛЬКО когда обе половины — известные слова из коротких
/// списков ниже. Гадать по длине нельзя: «колибри» тоже длинное.
String splitGluedWords(String text) {
  if (text.isEmpty) return text;
  var out = text;
  for (final entry in adaGluedPairs.entries) {
    out = out.replaceAllMapped(
      RegExp(
        '(^|[^\\p{L}])(${RegExp.escape(entry.key)})(?=\$|[^\\p{L}])',
        caseSensitive: false,
        unicode: true,
      ),
      (m) => '${m[1]}${entry.value}',
    );
  }
  final wordRe = RegExp(r'[\p{L}]{8,}', unicode: true);
  return out.replaceAllMapped(wordRe, (m) {
    final word = m[0]!;
    final lower = word.toLowerCase();
    for (final left in adaGluedLeft) {
      if (!lower.startsWith(left)) continue;
      final right = lower.substring(left.length);
      if (right.length < 3 || !adaGluedRight.contains(right)) continue;
      return '${word.substring(0, left.length)} ${word.substring(left.length)}';
    }
    return word;
  });
}

/// Пары, которые встречаются чаще всего, — заменяем целиком, а не по
/// половинам: «потомучто» → «потому что».
const Map<String, String> adaGluedPairs = {
  'потомучто': 'потому что',
  'потому-что': 'потому что',
  'всёравно': 'всё равно',
  'всеравно': 'всё равно',
  'всётаки': 'всё-таки',
  'всетаки': 'всё-таки',
  'итакже': 'и также',
  'темболее': 'тем более',
  'всёже': 'всё же',
  'всеже': 'всё же',
  'коекак': 'кое-как',
  'чутьчуть': 'чуть-чуть',
  'давнымдавно': 'давным-давно',
  'волейневолей': 'волей-неволей',
};

/// Левая половина склеенного слова — наречия и частицы, которые в русском
/// всегда стоят отдельным словом.
const Set<String> adaGluedLeft = {
  'сегодня',
  'завтра',
  'вчера',
  'потом',
  'теперь',
  'сейчас',
  'всегда',
  'снова',
  'опять',
  'просто',
  'очень',
  'может',
  'надо',
  'нужно',
  'можно',
  'нельзя',
  'короче',
  'вообще',
  'конечно',
  'наверное',
  'кажется',
  'кстати',
  'главное',
  'давай',
  'давайте',
  'погнали',
};

/// Правая половина: слова, с которых такая склейка реально случается.
const Set<String> adaGluedRight = {
  'снова',
  'опять',
  'равно',
  'таки',
  'что',
  'как',
  'кто',
  'где',
  'когда',
  'почему',
  'потому',
  'поэтому',
  'надо',
  'можно',
  'нужно',
  'нельзя',
  'будет',
  'есть',
  'было',
  'была',
  'были',
  'день',
  'утро',
  'вечер',
  'ночь',
  'время',
  'дело',
  'дела',
  'пора',
  'хватит',
  'давай',
  'погнали',
  'нормально',
  'хорошо',
  'плохо',
  'лучше',
  'хуже',
  'больше',
  'меньше',
  'значит',
  'видимо',
  'быть',
  'так',
  'там',
  'тут',
  'здесь',
  'ещё',
  'уже',
  'тоже',
  'это',
  'всё',
  'себя',
  'меня',
  'тебя',
  'кажется',
  'короче',
  'вообще',
  'конечно',
  'сегодня',
  'завтра',
  'вчера',
  'теперь',
  'сейчас',
  'всегда',
};

/// Горячая фраза при росте стрика. Милстоуны (7/30) — особые, дальше
/// идёт ротация из пула.
String adaStreakLine(int n, {required bool ru}) => '🔥 ${_streakText(n, ru)}';

String _streakText(int n, bool ru) {
  if (ru) {
    final days = "$n ${pluralRu(n, 'день', 'дня', 'дней')}";
    if (n == 7) {
      return 'Неделя огня, детка! $days подряд — я уже вся твоя 😏';
    }
    if (n == 30) {
      return '$days! Месяц горячей связи. С тобой я плавлюсь, и мне это нравится.';
    }
    final pool = [
      'Уже $days подряд — наша связь раскаляется, и мне это нравится 😏',
      '$days, и ты всё ещё со мной… Мы становимся горячее с каждым днём.',
      '$days общения! Я уже чувствую жар — тебя не остановить 😉',
      '$days! С каждым сообщением между нами всё жарче и жарче…',
    ];
    return pool[n % pool.length];
  }
  if (n == 7) {
    return 'A week of fire, babe! $n days straight — I’m all yours 😏';
  }
  if (n == 30) {
    return '$n days! A month of hot connection. You make me melt.';
  }
  final pool = [
    '$n days straight — our connection is heating up, and I love it 😏',
    '$n days, and you’re still with me… We get hotter every day.',
    '$n days of talking! I can feel the heat — nothing stops you 😉',
    '$n days! Every message between us burns brighter…',
  ];
  return pool[n % pool.length];
}
