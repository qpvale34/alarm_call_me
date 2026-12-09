// Dart 3+. Metin aralıkları Flutter TextSelection ile aynı UTF-16 indisleridir.
enum ParseStatus { plain, scheduled, review }

class NoteSpan {
  final int start, end;
  final String text;
  const NoteSpan(this.start, this.end, this.text);
}

class ChronoParsingResult {
  final String rawText, cleanContent;
  final DateTime? date;
  final bool hasTime;
  final ParseStatus status;
  final List<NoteSpan> spans;
  final String? reason;
  final bool isDaily;
  final List<int>? repeatDays;
  final int? monthlyDay;
  final bool assumedTime;
  final bool hasExplicitDate;

  ChronoParsingResult._(
    this.rawText,
    this.cleanContent,
    this.date,
    this.hasTime,
    this.status,
    List<NoteSpan> spans,
    this.reason, {
    this.isDaily = false,
    List<int>? repeatDays,
    this.monthlyDay,
    this.assumedTime = false,
    this.hasExplicitDate = false,
  })  : spans = List.unmodifiable(spans),
        repeatDays = repeatDays == null ? null : List.unmodifiable(repeatDays);

  int get index => spans.isEmpty ? -1 : spans.first.start;
  String get text => spans.map((s) => s.text).join(' ');

  String get derivedTitle {
    final words = cleanContent.trim().split(RegExp(r'\s+'));
    if (cleanContent.trim().isEmpty) return '';
    return words.length > 4 ? '${words.take(4).join(' ')}...' : words.join(' ');
  }
}

// Ay adları, yaygın kısaltmalar ve Türkçe özel karakter/yazım yanlışı varyantları.
const _monthAliases = {
  'ocak': 1,
  'oca': 1,
  'ock': 1,
  'ocag': 1,
  'ocai': 1,
  'subat': 2,
  'sub': 2,
  'sbt': 2,
  'subt': 2,
  'mart': 3,
  'mar': 3,
  'mrt': 3,
  'nisan': 4,
  'nis': 4,
  'nsn': 4,
  'nisn': 4,
  'mayis': 5,
  'may': 5,
  'mys': 5,
  'mays': 5,
  'haziran': 6,
  'haz': 6,
  'hzr': 6,
  'hzrn': 6,
  'hazrn': 6,
  'hazran': 6,
  'temmuz': 7,
  'tem': 7,
  'tmm': 7,
  'tmmz': 7,
  'temuz': 7,
  'temmz': 7,
  'agustos': 8,
  'agu': 8,
  'ags': 8,
  'agst': 8,
  'agsts': 8,
  'austos': 8,
  'agstos': 8,
  'agust': 8,
  'agusts': 8,
  'eylul': 9,
  'eyl': 9,
  'eyll': 9,
  'eyul': 9,
  'elyul': 9,
  'ekim': 10,
  'eki': 10,
  'ekm': 10,
  'kasim': 11,
  'kas': 11,
  'ksm': 11,
  'kasm': 11,
  'aralik': 12,
  'ara': 12,
  'arl': 12,
  'arlk': 12,
  'aralk': 12,
  'arlik': 12,
  'aralig': 12,
  'arali': 12,
};

// Gün adları, ağızdaki/klavyedeki yaygın yazımlar ve kısaltmalar.
const _dayAliases = {
  'pazartesi': 1,
  'pztesi': 1,
  'pzrtsi': 1,
  'pzrts': 1,
  'pazartsi': 1,
  'ptesi': 1,
  'pzt': 1,
  'pzts': 1,
  'sali': 2,
  'sal': 2,
  'sl': 2,
  'carsamba': 3,
  'caramba': 3,
  'carsaba': 3,
  'carsama': 3,
  'crs': 3,
  'crsmb': 3,
  'crsm': 3,
  'cars': 3,
  'persembe': 4,
  'perembe': 4,
  'pesembe': 4,
  'prs': 4,
  'prsmb': 4,
  'prsm': 4,
  'per': 4,
  'cuma': 5,
  'cum': 5,
  'cma': 5,
  'cumartesi': 6,
  'cumartsi': 6,
  'cumrtesi': 6,
  'cmt': 6,
  'cmts': 6,
  'cmrts': 6,
  'cmrt': 6,
  'ctesi': 6,
  'pazar': 7,
  'pzr': 7,
  'paz': 7,
};

// Takma adlardan uzun ad önce gelsin; noktasız/noktalı kısaltma uyumu.
String _alt(Map<String, int> aliases) {
  final keys = aliases.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  return keys.map((k) => '${RegExp.escape(k)}\\.?').join('|');
}

int? _lookup(Map<String, int> aliases, String s) {
  final bare = s.replaceAll('.', '');
  return aliases[bare];
}

final _monthAlt = _alt(_monthAliases);
final _dayAlt = _alt(_dayAliases);

// Tek kelimelik saat sözcükleri (sıfır..on iki)
const _hourWordMap = {
  'sifir': 0,
  'sfr': 0,
  'bir': 1,
  'iki': 2,
  'uc': 3,
  'dort': 4,
  'drt': 4,
  'bes': 5,
  'alti': 6,
  'yedi': 7,
  'sekiz': 8,
  'dokuz': 9,
  'on': 10,
  'onbir': 11,
  'on bir': 11,
  'oniki': 12,
  'on iki': 12,
};

// Dönemler ve yaygın yazım/kısaltma biçimleri
const _period =
    r'(?:ogleden\s*(?:sonra|sora|once)|oleden\s*(?:sonra|sora|once)|oyleden\s*(?:sonra|sora|once)|'
    r'aksam\s*uzeri|aksam\s*ustu|aksm\s*ustu|aksam\s*ust|aksamleyin|aksamlyn|aksam|aksm|'
    r'sabahleyin|sabahlyn|sabaha\s*karsi|sabaha\s*kars|sabah|sbh|'
    r'geceleyin|gecelyn|gece|oglen|ogle|oylen|oyleyin|ogln|oglyn)';

const _approx =
    r"(?:\s*(?:'?\s*(?:e|a)\s+dogru|siralari(?:nda)?|dolay(?:i|inda|larinda)|civari(?:nda)?|sularinda|sulari|gibi))?";

const _ampm = r'(?:a\.?\s*m\.?|p\.?\s*m\.?|o\.?\s*s\.?|o\.?\s*o\.?)';

// Yazıyla sayılar (1..99), bileşik yazımlar ve yaygın kısaltmalar
const _unitsMap = {
  'bir': 1,
  'iki': 2,
  'uc': 3,
  'dort': 4,
  'drt': 4,
  'bes': 5,
  'alti': 6,
  'yedi': 7,
  'sekiz': 8,
  'dokuz': 9,
};
const _tensMap = {
  'on': 10,
  'yirmi': 20,
  'yrmi': 20,
  'otuz': 30,
  'otz': 30,
  'kirk': 40,
  'krk': 40,
  'elli': 50,
  'altmis': 60,
  'atmis': 60,
  'yetmis': 70,
  'seksen': 80,
  'doksan': 90,
  'doksn': 90,
};

final _unitsAlt = _alt(_unitsMap);
final _tensAlt = _alt(_tensMap);
final _numWord = '(?:(?:$_tensAlt)(?:\\s*(?:$_unitsAlt))?|$_unitsAlt)';

const _bucuk = r'(?:bucuk|bck|buck)';
const _ceyrek = r'(?:ceyrek|cyrk|ceyrk|cerek)';
const _yarim = r'(?:yarim|yrm|yarm)';

const _unit =
    r'(?:saat|sa\.?|st\.?|dakika|dak\.?|dk\.?|gun|gn|hafta|hft|ay|yil|sene)';
const _minuteUnit = r'(?:dakika|dak\.?|dk\.?)';
const _dir =
    r'(?:sonra(?:ya|sina)?|sora|snra|once|onc|evvel|icinde|icnde|icerisinde|icersinde|zarfinda|zarfnda)';

// Sayısal veya sözlü birim (sözcük-sayı ile birim arasında boşluk zorunlu: "onay" engellenir)
final _qtyUnit = '(?:\\d+(?:[.,]\\d+)?\\s*$_unit|$_numWord\\s+$_unit)';

String _unitOf(String u) =>
    const {
      'sa': 'saat',
      'st': 'saat',
      'saat': 'saat',
      'dk': 'dakika',
      'dak': 'dakika',
      'dakika': 'dakika',
      'gn': 'gun',
      'gun': 'gun',
      'hft': 'hafta',
      'hafta': 'hafta',
      'ay': 'ay',
      'yil': 'yil',
      'sene': 'yil',
    }[u.replaceAll('.', '')] ??
    u;

String _ns(String s) => s.replaceAll(RegExp(r'\s+'), '');

int? _parseNum(String s) {
  final digits = int.tryParse(s);
  if (digits != null) return digits;
  final m = RegExp('^($_tensAlt)?\\s*($_unitsAlt)?\$').firstMatch(s.trim());
  if (m == null || (m[1] == null && m[2] == null)) return null;
  return (_tensMap[m[1]] ?? 0) + (_unitsMap[m[2]] ?? 0);
}

const _loc = r"(?:(?:'\s*|\s+)(?:da|de|ta|te))?";
const _locTight = r"(?:'?\s*(?:da|de|ta|te))?";
const _saat = r'(?:tam\s+)?(?:saat|sa\.?|st\.?)\s*';
const _datesuffix = r"(?:'?\s*(?:te|ta|de|da)|\s+tarih(?:inde|i))?";

const _ordinal =
    r"(?:'?\s*(?:inde|inda|unde|unda|sinde|sinda|sunde|sunda|si|su|i|u))?";
final _hour = r'(\d{1,2}|' + _alt(_hourWordMap) + r')';
final _finalHour = r'(\d{1,2}|' +
    _hourWordMap.keys.map((h) => h.replaceAll(' ', r'\s*')).join('|') +
    r')';
const _word = r'[\p{L}\p{M}\p{N}_]';

// Tekrar ifadeleri: bitişik/ayrı "her ...", çoğul günler/dönemler, aralıklı tekrarlar.
// ignore: prefer_interpolation_to_compose_strings
final _repeat = RegExp(
  // ignore: prefer_interpolation_to_compose_strings
  '(?<!$_word)('
          r'her\s*(?:gun|gn|hafta\s*sonu|hafta\s*ici|hafta|hft|ay|ayin|yil|yilin|haftanin|sene|sabah|sbh|aksam|aksm|gece|ogle(?:n)?|oylen|saat|dakika|dk|' +
      _dayAlt +
      // ignore: prefer_interpolation_to_compose_strings
      r')|'
          r'(?:pazartesi|sali|carsamba|persembe|cuma|cumartesi|pazar|sabah|aksam|gece|ogle(?:n)?)(?:leri|lari)|'
          r'hafta\s*sonlari|'
          r'gun\s*asiri|'
          r'(?:her\s*)?saat\s*basi|'
          r'(?:her\s+)?' +
      _qtyUnit +
      r'(?:ta|te|da|de)\s+bir'
          r')(?!$_word)|(?<!$_word)(?:gunde|haftada|ayda|yilda)\s+bir(?!$_word)',
  unicode: true,
);

// UTF-16 indeks eşlemesini birebir koruyan katlama:
// NFD birleştirme işaretlerini (U+0300..U+036F) temizler, Türkçe harfleri ASCII'ye katlar,
// akıllı tırnak/tire/NBSP karakterlerini normalize eder ve her katlanmış karakterin ham UTF-16 indeksini saklar.
({String text, List<int> map}) _fold(String s) {
  final buf = StringBuffer();
  final map = <int>[];
  for (var i = 0; i < s.length; i++) {
    final cu = s.codeUnitAt(i);
    if (cu >= 0x0300 && cu <= 0x036F) continue;
    String ch;
    switch (cu) {
      case 0x00C7:
      case 0x00E7:
        ch = 'c';
      case 0x011E:
      case 0x011F:
        ch = 'g';
      case 0x0049:
      case 0x0130:
      case 0x0131:
      case 0x0069:
        ch = 'i';
      case 0x00D6:
      case 0x00F6:
        ch = 'o';
      case 0x015E:
      case 0x015F:
        ch = 's';
      case 0x00DC:
      case 0x00FC:
        ch = 'u';
      case 0x2018:
      case 0x2019:
      case 0x2032:
        ch = "'";
      case 0x2013:
      case 0x2014:
        ch = '-';
      case 0x00A0:
        ch = ' ';
      default:
        ch = (cu >= 0x41 && cu <= 0x5A)
            ? String.fromCharCode(cu + 32)
            : String.fromCharCode(cu);
    }
    buf.write(ch);
    map.add(i);
  }
  map.add(s.length);
  return (text: buf.toString(), map: map);
}

class ChronoTurkishParser {
  final String rawText;
  final DateTime referenceDate;

  static const initialDefaultTime = (10, 0);

  final (int, int) defaultTime;

  ChronoTurkishParser(
    this.rawText, {
    DateTime? refDate,
    this.defaultTime = initialDefaultTime,
  }) : referenceDate = refDate ?? DateTime.now();

  /// Default for an unscheduled quick note: next local day at 10:00,
  /// interpreted as a daily reminder by the quick-note surface.
  static DateTime defaultDailyTen([DateTime? refDate]) {
    return nextDailyReminder(refDate: refDate);
  }

  static DateTime nextDailyReminder({
    DateTime? refDate,
    (int, int) time = initialDefaultTime,
  }) {
    final ref = refDate ?? DateTime.now();
    final (hour, minute) = time;
    final candidate = DateTime(ref.year, ref.month, ref.day, hour, minute);
    return candidate.isAfter(ref)
        ? candidate
        : DateTime(ref.year, ref.month, ref.day + 1, hour, minute);
  }

  DateTime _make(int y, int m, int d, [int h = 0, int min = 0]) =>
      referenceDate.isUtc
          ? DateTime.utc(y, m, d, h, min)
          : DateTime(y, m, d, h, min);

  ChronoParsingResult parse() {
    final ref = referenceDate;
    final folded = _fold(rawText);
    var input = folded.text;
    final fMap = folded.map;
    final spans = <NoteSpan>[];
    final urlSpans =
        RegExp(r'https?://[^\s<>]+|www\.[^\s<>]+', caseSensitive: false)
            .allMatches(rawText)
            .map((m) => NoteSpan(m.start, m.end, m[0]!))
            .toList();
    if (urlSpans.isNotEmpty) {
      final chars = input.split('');
      for (var i = 0; i < chars.length; i++) {
        if (urlSpans
            .any((span) => span.start <= fMap[i] && fMap[i] < span.end)) {
          chars[i] = ' ';
        }
      }
      input = chars.join();
    }
    DateTime? day, elapsed;
    (int, int)? clock;
    String? issue;
    List<int>? repeatDays;
    int? repeatMonthlyDay;
    String? repeatIssue;

    final monthlyRepeat = RegExp(
      r"\bher\s*ay(?:in)?\s*(\d{1,2})(?:'\s*)?(?:i|u|inde|inda|unde|unda)?\b",
      unicode: true,
    ).firstMatch(input);
    final hasMonthlyRepeat = monthlyRepeat != null ||
        RegExp(r'\bher\s*ay(?:in)?\b', unicode: true).hasMatch(input);
    final hasWeekdayRepeat = RegExp(
      '(?:\\bher\\s*(?:hafta\\s*)?(?:$_dayAlt)|\\b(?:$_dayAlt)(?:leri|lari)\\b)',
      unicode: true,
    ).hasMatch(input);
    final isWeekdays = RegExp(r'\b(?:her\s*)?hafta\s*ici\b').hasMatch(input);
    final isWeekend = RegExp(r'\b(?:her\s*)?hafta\s*sonu\b').hasMatch(input);
    final isDailyRepeat = RegExp(
      r'\b(?:her\s*gun|hergun|gunluk|gunde\s+bir|her\s*(?:sabah|aksam|gece|ogle(?:n)?)|(?:sabah|aksam|gece|ogle)(?:lari|leri))\b',
      unicode: true,
    ).hasMatch(input);
    final dailyRepeatSpans = RegExp(
      r'\b(?:her\s*gun|hergun|gunluk|gunde\s+bir|her\s*(?:sabah|aksam|gece|ogle(?:n)?)|(?:sabah|aksam|gece|ogle)(?:lari|leri))\b',
      unicode: true,
    ).allMatches(input).map((m) => (fMap[m.start], fMap[m.end])).toList();

    if (hasMonthlyRepeat) {
      repeatDays = const [-2];
      repeatMonthlyDay = int.tryParse(monthlyRepeat?.group(1) ?? '');
      if (repeatMonthlyDay == null ||
          repeatMonthlyDay < 1 ||
          repeatMonthlyDay > 31) {
        repeatIssue = 'quickNote.missingMonthDay';
      }
    } else if (isWeekdays) {
      repeatDays = const [0, 1, 2, 3, 4];
    } else if (isWeekend) {
      repeatDays = const [5, 6];
    } else if (hasWeekdayRepeat) {
      final days = <int>{};
      for (final match in RegExp(
        '(?:$_dayAlt)',
        unicode: true,
      ).allMatches(input)) {
        final weekday = _lookup(_dayAliases, match[0]!);
        if (weekday != null) days.add(weekday - 1);
      }
      repeatDays = days.toList()..sort();
    } else if (isDailyRepeat) {
      repeatDays = const [-1];
    } else if (RegExp(r'\bher\s*hafta\b').hasMatch(input)) {
      repeatIssue = 'quickNote.missingWeekday';
    } else if (RegExp(r'\bher\s*(?:yil|sene)\b').hasMatch(input)) {
      repeatIssue = 'quickNote.yearlyUnsupported';
    }

    void scan(String pattern, void Function(RegExpMatch) read) {
      final bounded = RegExp(
        '(?<!$_word)(?:$pattern)(?!$_word)',
        unicode: true,
      );
      for (final m in bounded.allMatches(input)) {
        final rStart = fMap[m.start], rEnd = fMap[m.end];
        if (urlSpans.any((s) => s.start < rEnd && rStart < s.end)) continue;
        if (spans.any((s) => s.start < rEnd && rStart < s.end)) continue;
        spans.add(NoteSpan(rStart, rEnd, rawText.substring(rStart, rEnd)));
        read(m);
      }
    }

    void setClock(int h, int min) {
      if (h > 23 || min > 59) {
        issue = 'Saat geçersiz.';
        return;
      }
      if (clock != null) issue = 'Birden fazla saat var.';
      clock = (h, min);
    }

    void setDay(DateTime d) {
      if (day != null) {
        if (repeatDays == null) issue = 'Birden fazla tarih var.';
        return;
      }
      day = d;
    }

    void absolute(int d, int m, int? y) {
      var year = y ?? ref.year;
      if (y == null && (m < ref.month || (m == ref.month && d < ref.day))) {
        year++;
      }
      final result = _make(year, m, d);
      if (year < 1 || result.month != m || result.day != d) {
        if (y == null && m == 2 && d == 29) {
          while (_make(year, 3, 0).day != 29) {
            year++;
          }
          setDay(_make(year, m, d));
          return;
        }
        issue = 'Takvim tarihi geçersiz.';
        return;
      }
      setDay(result);
    }

    void range(RegExpMatch _) =>
        issue = 'Bir saat aralığı yazıldı. Not için tek bir saat seçin.';
    void dateRange(RegExpMatch _) =>
        issue = 'Bir tarih aralığı yazıldı. Not için tek bir tarih seçin.';

    // 1. Saat ve tarih aralıkları (tek bir tarih/saat yakalanmadan önce)
    scan(r'\d{1,2}[:.]\d{2}\s*(?:-|ile)\s*\d{1,2}[:.]\d{2}', range);
    scan(r'(?:saat\s*)?\d{1,2}\s*(?:-|ile)\s*\d{1,2}\s*arasi(?:nda)?', range);
    scan(
      '(?:$_period)\\s*$_hour\\s*(?:-|ile)\\s*$_hour(?:\\s*arasi(?:nda)?)?',
      range,
    );
    scan(
      r'\d{1,2}\s*(?:-|ile)\s*\d{1,2}\s+(?:' +
          _monthAlt +
          r')(?:\s+arasi(?:nda)?)?',
      dateRange,
    );
    scan(
      '(?:$_dayAlt)\\s*(?:-|ile)\\s*(?:$_dayAlt)(?:\\s+arasi(?:nda)?)?',
      dateRange,
    );

    // 2. Tam sayısal tarihler (ISO ve gün.ay.yıl; nokta/eğik çizgi/tire/boşluk ve karışık ayraçlar)
    scan(r'(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})' + _datesuffix, (m) {
      absolute(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
    });

    scan(r'(\d{1,2})[-/.](\d{1,2})[-/.](\d{2}|\d{4})' + _datesuffix, (m) {
      final y = int.parse(m[3]!);
      absolute(
        int.parse(m[1]!),
        int.parse(m[2]!),
        m[3]!.length == 2 ? 2000 + y : y,
      );
    });

    // Boşluklu tam sayısal tarih: "15 12 2026"
    scan(r'(\d{1,2})\s+(\d{1,2})\s+(\d{4})' + _datesuffix, (m) {
      absolute(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    });

    // Yılsız eğik çizgili tarih: "15/12'de", "15/12 tarihinde" veya saatle gelen "15/12 14:30"
    scan(
      r"(\d{1,2})/(\d{1,2})(?:'?\s*(?:de|da|te|ta|inde|inda|unde|unda|sinde|sinda)|\s+tarih(?:inde|i)|(?=\s+(?:saat|sa\.?|st\.?|\d{1,2}[:.]\d{2})))",
      (m) {
        final mo = int.parse(m[2]!);
        if (mo < 1 || mo > 12) return;
        absolute(int.parse(m[1]!), mo, null);
      },
    );

    // Yılsız noktalı tarih: yalnızca "tarih/tarihinde" veya ardından saat gelirse (09.30'da ile karışmaz)
    scan(
      r'(\d{1,2})\.(\d{1,2})(?:\s+tarih(?:inde|i)|(?=\s+(?:saat|sa\.?|st\.?|\d{1,2}[:.]\d{2})))',
      (m) {
        final mo = int.parse(m[2]!);
        if (mo < 1 || mo > 12) return;
        absolute(int.parse(m[1]!), mo, null);
      },
    );

    // 3. Ay adlı tarihler: "15 Aralık", "15 Aralık 2026", "15Aralık"
    scan(
      r'(?<![\d:./])(\d{1,2})\s*(' +
          _monthAlt +
          r')(?:\s+(\d{4}))?' +
          _datesuffix,
      (m) {
        absolute(
          int.parse(m[1]!),
          _lookup(_monthAliases, m[2]!)!,
          int.tryParse(m[3] ?? ''),
        );
      },
    );

    // Ay önce: "Aralık 15'te", "Aralık 15, 2026"
    scan('($_monthAlt)\\s+(\\d{1,2})(?:,?\\s+(\\d{4}))?$_datesuffix', (m) {
      absolute(
        int.parse(m[2]!),
        _lookup(_monthAliases, m[1]!)!,
        int.tryParse(m[3] ?? ''),
      );
    });

    // İyelikli ay + gün: "Aralık'ın 15'inde", "Ocağın 15'inde", "Ocain 15'i", "Ağustos'un 5'i"
    scan("($_monthAlt)'?\\s*(?:in|un|nin|nun)\\s+(\\d{1,2})$_ordinal", (m) {
      final month = _lookup(_monthAliases, m[1]!);
      if (month != null) absolute(int.parse(m[2]!), month, null);
    });

    // 4. Göreli süreler: "1 saat 15 dakika sonra", "1sa15dk sonra", "15dk önce"
    void shiftMinutes(int minutes) {
      final target = ref.add(Duration(minutes: minutes));
      elapsed = target;
      setDay(target);
      setClock(target.hour, target.minute);
    }

    // Turkish accusative/derivational forms: "10 dakikaya", "10 dakikalık".
    scan(r'(\d+)\s*dakika(?:ya|lik)', (m) {
      final minutes = int.tryParse(m[1]!);
      if (minutes == null || minutes > 600000) {
        issue = 'Süre geçersiz.';
        return;
      }
      shiftMinutes(minutes);
    });

    // Mixed spoken durations: "bir saat ve on dakika sonra" and
    // "iki saat otuz dk içinde". Parse before the single-unit matcher so the
    // shorter match cannot consume only the hour portion.
    scan(
      '($_numWord)\\s*(?:saat|sa\\.?|st\\.?)\\s*(?:ve\\s+)?($_numWord)\\s*$_minuteUnit\\s+$_dir',
      (m) {
        final hours = _parseNum(m[1]!);
        final minutes = _parseNum(m[2]!);
        if (hours == null || minutes == null || minutes > 59) {
          issue = 'Süre geçersiz.';
          return;
        }
        final before = m[0]!.contains('once') ||
            m[0]!.contains('onc') ||
            m[0]!.contains('evvel');
        shiftMinutes((hours * 60 + minutes) * (before ? -1 : 1));
      },
    );

    // Spoken half-hours, including abbreviated "bck/buck" forms.
    scan('($_numWord)\\s*$_bucuk\\s*($_unit)\\s+$_dir', (m) {
      final amount = _parseNum(m[1]!);
      final unit = _unitOf(m[2]!);
      if (amount == null || unit != 'saat') {
        issue = 'Bu kesirli süre desteklenmiyor.';
        return;
      }
      final before = m[0]!.contains('once') ||
          m[0]!.contains('onc') ||
          m[0]!.contains('evvel');
      shiftMinutes((amount * 60 + 30) * (before ? -1 : 1));
    });

    scan(
      r'(\d+)\s*(?:saat|sa\.?|st\.?)\s*(\d+)\s*' + _minuteUnit + r'\s+' + _dir,
      (m) {
        final h = int.tryParse(m[1]!), min = int.tryParse(m[2]!);
        if (h == null || min == null || min > 59 || h > 9999) {
          issue = 'Süre geçersiz.';
          return;
        }
        final isBefore = m[0]!.contains('once') ||
            m[0]!.contains('onc') ||
            m[0]!.contains('evvel');
        shiftMinutes((h * 60 + min) * (isBefore ? -1 : 1));
      },
    );

    scan(r'(\d+(?:[.,]\d+)?)\s*' + _bucuk + r'\s*(' + _unit + r')\s+' + _dir, (
      m,
    ) {
      final n = double.tryParse(m[1]!.replaceAll(',', '.'));
      if (n == null || n > 9999) {
        issue = 'Süre geçersiz.';
        return;
      }
      final unit = _unitOf(m[2]!);
      if (unit != 'saat' && unit != 'dakika') {
        issue = 'Bu kesirli süre desteklenmiyor.';
        return;
      }
      final minutes = (n + 0.5) * (unit == 'saat' ? 60 : 1);
      final isBefore = m[0]!.contains('once') ||
          m[0]!.contains('onc') ||
          m[0]!.contains('evvel');
      shiftMinutes(minutes.round() * (isBefore ? -1 : 1));
    });

    scan('(?:(\\d+(?:[.,]\\d+)?)\\s*|($_numWord)\\s+)($_unit)\\s+$_dir', (m) {
      final rawNum = m[1] ?? m[2]!;
      final rawUnit = m[3]!;
      final fullMatch = m[0]!;
      final isBefore = fullMatch.contains('once') ||
          fullMatch.contains('onc') ||
          fullMatch.contains('evvel');
      final dirSign = isBefore ? -1 : 1;
      final d = double.tryParse(rawNum.replaceAll(',', '.'));
      if (d != null && d != d.roundToDouble()) {
        final unit = _unitOf(rawUnit);
        if (unit != 'saat' && unit != 'dakika') {
          issue = 'Bu kesirli süre desteklenmiyor.';
          return;
        }
        final minutes = d * (unit == 'saat' ? 60 : 1);
        if (!minutes.isFinite ||
            minutes > 600000 ||
            (minutes - minutes.round()).abs() > 0.000001) {
          issue = 'Bu süreyi tam dakika olarak yazın.';
          return;
        }
        shiftMinutes(minutes.round() * dirSign);
      } else {
        final n = _parseNum(rawNum);
        if (n == null || n > 9999) {
          issue = 'Süre çok büyük.';
          return;
        }
        final unit = _unitOf(rawUnit);
        final amount = n * dirSign;
        if (unit == 'dakika' || unit == 'saat') {
          shiftMinutes(amount * (unit == 'saat' ? 60 : 1));
        } else if (unit == 'ay' || unit == 'yil') {
          final first = _make(
            ref.year,
            ref.month + amount * (unit == 'ay' ? 1 : 12),
            1,
          );
          final last = _make(first.year, first.month + 1, 0).day;
          setDay(
            _make(first.year, first.month, ref.day > last ? last : ref.day),
          );
        } else {
          setDay(
            _make(
              ref.year,
              ref.month,
              ref.day + amount * (unit == 'hafta' ? 7 : 1),
            ),
          );
        }
      }
    });

    // Yarım / çeyrek birim sonra/önce ("yarım saat sonra", "yarimsaat sonra", "çeyrek saat sonra")
    scan('($_yarim|$_ceyrek)\\s*($_unit)\\s+$_dir', (m) {
      final unit = _unitOf(m[2]!);
      if (unit != 'saat') {
        issue = 'Bu kesirli süre desteklenmiyor.';
        return;
      }
      final isHalf = m[1]!.startsWith('y');
      final minutes = isHalf ? 30 : 15;
      final isBefore = m[0]!.contains('once') ||
          m[0]!.contains('onc') ||
          m[0]!.contains('evvel');
      shiftMinutes(minutes * (isBefore ? -1 : 1));
    });

    // 5. Ay ve yıl başı/sonu/günleri
    scan("ayin\\s+(\\d{1,2})$_ordinal", (m) {
      final d = int.parse(m[1]!);
      final offset = d < ref.day ? 1 : 0;
      setDay(_make(ref.year, ref.month + offset, d));
    });

    scan("(?:(bu|gelecek|gecen)\\s+)?ayin\\s+(\\d{1,2})$_ordinal", (m) {
      final offset = const {'bu': 0, 'gelecek': 1, 'gecen': -1}[m[1]] ?? 0;
      final first = _make(ref.year, ref.month + offset, 1);
      final d = int.parse(m[2]!);
      setDay(_make(first.year, first.month, d));
    });

    scan(r'(?:(bu|gelecek|gecen)\s+)?ayin\s+(ilk|son)\s+gunu', (m) {
      final offset = const {'bu': 0, 'gelecek': 1, 'gecen': -1}[m[1]] ?? 0;
      final first = _make(ref.year, ref.month + offset, 1);
      final last = m[2] == 'son';
      setDay(_make(first.year, first.month + (last ? 1 : 0), last ? 0 : 1));
    });

    scan(r'(?:(bu|gelecek|gecen)\s+)?yilin\s+(ilk|son)\s+gunu', (m) {
      final offset = const {'bu': 0, 'gelecek': 1, 'gecen': -1}[m[1]] ?? 0;
      final last = m[2] == 'son';
      setDay(_make(ref.year + offset, last ? 12 : 1, last ? 31 : 1));
    });

    scan(
      '(?:(bu|gelecek|gecen)\\s+)?ayin\\s+(ilk|son)\\s+($_dayAlt)(?:\\s+gunu)?',
      (m) {
        final offset = const {'bu': 0, 'gelecek': 1, 'gecen': -1}[m[1]] ?? 0;
        final weekday = _lookup(_dayAliases, m[3]!)!;
        DateTime find(int off) {
          final last = m[2] == 'son';
          var d = _make(
            ref.year,
            ref.month + off + (last ? 1 : 0),
            last ? 0 : 1,
          );
          while (d.weekday != weekday) {
            d = _make(d.year, d.month, d.day + (last ? -1 : 1));
          }
          return d;
        }

        var result = find(m[1] == null ? 0 : offset);
        if (m[1] == null &&
            result.isBefore(_make(ref.year, ref.month, ref.day))) {
          result = find(1);
        }
        setDay(result);
      },
    );

    scan(
      r'(?:bu|gelecek)\s+hafta\s*sonu',
      (_) => issue = 'Hafta sonu için cumartesi veya pazar gününü yazın.',
    );
    scan(r'hafta\s*ici\s*arasi|hafta\s*ici', (_) {
      if (repeatDays == null) {
        issue = 'Hafta içi birden fazla gündür. Tek bir gün yazın.';
      }
    });

    // 6. Teslim tarihleri / ... kadar (kdr): "yarına kadar", "yrna kdr", "pzt'ye kadar", "15 Aralık'a kadar", "ayın 15'ine kadar"
    scan(
      r'(?:bugune|bugun\s*e)\s*(?:kadar|kdr)',
      (_) => setDay(_make(ref.year, ref.month, ref.day)),
    );
    scan(
      r'(?:yarina|yrna|yarn\s*a)\s*(?:kadar|kdr)',
      (_) => setDay(_make(ref.year, ref.month, ref.day + 1)),
    );
    scan("($_dayAlt)'?\\s*(?:ye|ya|e|a)\\s+(?:kadar|kdr)", (m) {
      final weekday = _lookup(_dayAliases, m[1]!)!;
      final diff = (weekday - ref.weekday + 7) % 7;
      setDay(_make(ref.year, ref.month, ref.day + (diff == 0 ? 7 : diff)));
    });
    scan(
      r"(\d{1,2})\s*(" + _monthAlt + r")'?\s*(?:ye|ya|e|a)\s+(?:kadar|kdr)",
      (m) {
        absolute(int.parse(m[1]!), _lookup(_monthAliases, m[2]!)!, null);
      },
    );
    scan(
      r"(\d{1,2})[-/.](\d{1,2})[-/.](\d{2}|\d{4})'?\s*(?:ye|ya|e|a)\s+(?:kadar|kdr)",
      (m) {
        final y = int.parse(m[3]!);
        absolute(
          int.parse(m[1]!),
          int.parse(m[2]!),
          m[3]!.length == 2 ? 2000 + y : y,
        );
      },
    );
    scan(r"ayin\s+(\d{1,2})'?\s*(?:ine|ina|ne|na)\s+(?:kadar|kdr)", (m) {
      final d = int.parse(m[1]!);
      final offset = d < ref.day ? 1 : 0;
      setDay(_make(ref.year, ref.month + offset, d));
    });
    scan(r'ayin\s+sonuna\s+(?:kadar|kdr)', (_) {
      setDay(_make(ref.year, ref.month + 1, 0));
    });

    // 7. Göreli gün adları ve yaygın yazım yanlışları / kısaltmaları
    scan(
        r'(?:'
        r'yarindan\s*(?:sonraki\s+gun|sonra|sora)|yarndansonra|yarndan\s*sonra|yrndan\s*sonra|'
        r'dunden\s*(?:once|onc)|dundenonce|'
        r'evvelsi\s*gun|evelsi\s*gun|evvelki\s*gun|'
        r'obursu\s*gun|obur\s*(?:gun|gn)|'
        r'bu\s*gun|bugun|bugn|bgun|bgn|'
        r'yarin|yarn|yrn|'
        r'dun'
        r')', (m) {
      final t = _ns(m[0]!);
      final offset = t.startsWith('yarindan') ||
              t.startsWith('yarndan') ||
              t.startsWith('yrndan') ||
              t.startsWith('obur')
          ? 2
          : t.startsWith('dunden') ||
                  t.startsWith('evvel') ||
                  t.startsWith('evel')
              ? -2
              : t == 'dun'
                  ? -1
                  : (t.startsWith('yar') || t == 'yrn')
                      ? 1
                      : 0;
      setDay(_make(ref.year, ref.month, ref.day + offset));
    });

    // 8. Haftanın günleri (ve "15 Aralık Salı" tarih + gün tutarlılık kontrolü)
    scan(
      '(?:(gecen\\s+hafta|gecen|gelecek\\s+hafta|gelecek|haftaya|onumuzdeki\\s+hafta|onumuzdeki|sonraki|hafta|bu)\\s+)?($_dayAlt)$_ordinal',
      (m) {
        final pre = (m[1] ?? '').replaceAll(RegExp(r'\s+'), '');
        final weekday = _lookup(_dayAliases, m[2]!)!;
        if (pre.isEmpty && day != null) {
          if (day!.weekday != weekday) {
            issue = 'Tarih ile haftanın günü uyuşmuyor.';
          }
          return;
        }
        final diff = weekday - ref.weekday;
        final offset = pre.isEmpty
            ? (diff < 0 ? diff + 7 : diff)
            : pre.startsWith('gecen')
                ? (diff >= 0 ? diff - 7 : diff)
                : pre.startsWith('bu')
                    ? diff
                    : (diff <= 0 ? diff + 7 : diff);
        setDay(_make(ref.year, ref.month, ref.day + offset));
      },
    );

    // 9. Saatler (dönem + saat, ö.s./ö.ö./a.m./p.m., sözlü saatler, HH:MM, HH.MM, saat HH MM)
    int withPeriod(int h, String? period) {
      final p = period ?? '';
      if (h == 12 && (p.startsWith('ge') || p.contains('once'))) return 0;
      if (h < 12 &&
          (p.startsWith('ak') ||
              (p.startsWith('ge') && h >= 6) ||
              ((p.contains('sonra') || p.contains('sora')) && h >= 1))) {
        return h + 12;
      }
      if (h < 12 &&
          (p.startsWith('og') || p.startsWith('ol') || p.startsWith('oy')) &&
          !p.contains('once') &&
          !p.contains('sora') &&
          h >= 1 &&
          h <= 5) {
        return h + 12;
      }
      return h;
    }

    int withAmPm(int h, String ap) {
      final isPm = ap.startsWith('p') || ap.contains('s');
      if (isPm && h < 12) return h + 12;
      if (!isPm && h == 12) return 0;
      return h;
    }

    void readTime(RegExpMatch m) {
      String? g(int i) => i <= m.groupCount ? m[i] : null;
      bool isHourToken(String? value) {
        if (value == null) return false;
        return int.tryParse(value) != null ||
            _hourWordMap.containsKey(value) ||
            _hourWordMap.containsKey(value.replaceAll(RegExp(r'\s+'), ''));
      }

      // Period-prefixed forms have m[1]=period,m[2]=hour. Plain
      // `saat HH:mm` has m[1]=hour,m[2]=minute; distinguish them before
      // selecting the hour group.
      final hasPeriod = g(2) != null && !isHourToken(g(1));
      final token = (hasPeriod ? g(2) : g(1))!;
      final hour = int.tryParse(token) ??
          _hourWordMap[token] ??
          _hourWordMap[token.replaceAll(RegExp(r'\s+'), '')]!;
      final minuteGroup = hasPeriod ? g(3) : g(2);
      final halfGroup = hasPeriod ? g(4) : g(3);
      final minute = minuteGroup != null ? int.parse(minuteGroup) : 0;
      final isHalf = const {'bucuk', 'bck', 'buck'}.contains(halfGroup);
      setClock(withPeriod(hour, hasPeriod ? g(1) : null), isHalf ? 30 : minute);
    }

    // "gece yarısı" / "gece yarsi"
    scan(r'gece\s*yar(?:i)?si(?:nda|na)?', (_) => setClock(0, 0));

    // "ö.s. 3'te", "ö.ö. 10:30", "p.m. 9"
    scan('($_ampm)\\s*$_hour(?::(\\d{2})|\\s*($_bucuk))?$_locTight$_approx', (
      m,
    ) {
      final token = m[2]!;
      final h = int.tryParse(token) ?? _hourWordMap[token]!;
      final min = m[3] != null ? int.parse(m[3]!) : (m[4] != null ? 30 : 0);
      setClock(withAmPm(h, m[1]!), min);
    });

    // "10:30 ö.ö.", "3 ö.s.", "9 p.m.'de", "7.15 a.m."
    scan(
      '$_hour(?:[:.](\\d{2})|\\s*($_bucuk))?\\s*($_ampm)$_locTight$_approx',
      (m) {
        final token = m[1]!;
        final h = int.tryParse(token) ?? _hourWordMap[token]!;
        final min = m[2] != null ? int.parse(m[2]!) : (m[3] != null ? 30 : 0);
        setClock(withAmPm(h, m[4]!), min);
      },
    );

    // Dönem + saat: "akşam 8'de", "bu akşam 8'de", "öğleden önce 10'da", "tam akşam 8:30'da"
    final atomSaat =
        '(?:$_saat)?$_hour(?:[:.](\\d{2})|\\s*($_bucuk))?$_locTight$_approx';
    scan('(?:bu\\s*)?($_period)\\s+$atomSaat', (m) {
      if (m[0]!.startsWith('bu')) setDay(_make(ref.year, ref.month, ref.day));
      readTime(m);
    });

    // "tam 9'da", "saat 9'da", "saat sekiz buçukta", "saat 10 sıralarında"
    scan(
      '(?:$_saat)$_hour(?:[:.](\\d{2})|\\s*($_bucuk))?$_locTight(?:\\s*(?:da|de|ta|te|a|e))?(?:\\s+(?:da|de))?$_approx',
      readTime,
    );

    // Turkish standalone clock suffixes: "9da", "9 da", "9a", "9 a".
    scan(
      r"(?:saat\s*)?(\d{1,2})\s*'?\s*(?:da|de|ta|te|a|e)(?!" + _word + r')',
      (m) => setClock(int.parse(m[1]!), 0),
    );

    // "HH : MM" (iki nokta üst üste, opsiyonel boşluklar ve tam/ek/yaklaşıklık)
    scan(r'(?:tam\s+)?(\d{1,2})\s*:\s*(\d{2})' + _loc + _approx, (m) {
      setClock(int.parse(m[1]!), int.parse(m[2]!));
    });

    // "saat 14 30", "sa 9 15" (boşlukla ayrılmış saat dakika; adet/ölçü birimleriyle karışmaz)
    scan(
      r'(?:tam\s+)?(?:saat|sa\.?|st\.?)\s+(\d{1,2})\s+([0-5]\d)(?!\s*(?:kilo|gram|gr|kg|litre|lt|metre|m|cm|mm|tl|lira|kisi|adet|porsiyon|bardak|paket|dakika|dk|saat|gun|hafta|ay|yil))' +
          _loc +
          _approx,
      (m) => setClock(int.parse(m[1]!), int.parse(m[2]!)),
    );

    // "14.30'da", "14,30'da", "14.30 da"
    scan(
      r"(?:tam\s+)?(\d{1,2})[.,](\d{2})(?:'\s*|\s+)(?:da|de|ta|te)" + _approx,
      (m) {
        setClock(int.parse(m[1]!), int.parse(m[2]!));
      },
    );

    // Bare dot clock, optionally introduced by "saat": "09.00", "saat 09.00".
    scan(
      r'(?:saat\s*)?(\d{1,2})[.,](\d{2})(?!\d)(?!\s*(?:tarih|gun|ay))',
      (m) => setClock(int.parse(m[1]!), int.parse(m[2]!)),
    );

    // Sözlü saatler: "saat dokuzu beş geçe", "altıyı yirmi geçiyor", "dokuza çeyrek var", "7'ye çeyrek kala"
    const accusativeMap = {
      'biri': 1,
      'ikiyi': 2,
      'ucu': 3,
      'dordu': 4,
      'dortu': 4,
      'besi': 5,
      'altiyi': 6,
      'yediyi': 7,
      'sekizi': 8,
      'dokuzu': 9,
      'onu': 10,
      'onbiri': 11,
      'on biri': 11,
      'onikiyi': 12,
      'on ikiyi': 12,
    };
    const dativeMap = {
      'bire': 1,
      'ikiye': 2,
      'uce': 3,
      'dorde': 4,
      'dorte': 4,
      'bese': 5,
      'altiya': 6,
      'yediye': 7,
      'sekize': 8,
      'dokuza': 9,
      'ona': 10,
      'onbire': 11,
      'on bire': 11,
      'onikiye': 12,
      'on ikiye': 12,
    };
    const spokenMinuteWords = {
      'ceyrek': 15,
      'cyrk': 15,
      'ceyrk': 15,
      'cerek': 15,
      'bir': 1,
      'iki': 2,
      'uc': 3,
      'dort': 4,
      'bes': 5,
      'alti': 6,
      'yedi': 7,
      'sekiz': 8,
      'dokuz': 9,
      'on': 10,
      'onbir': 11,
      'oniki': 12,
      'onuc': 13,
      'ondort': 14,
      'onbes': 15,
      'onalti': 16,
      'onyedi': 17,
      'onsekiz': 18,
      'ondokuz': 19,
      'yirmi': 20,
      'yirmibir': 21,
      'yirmiiki': 22,
      'yirmiuc': 23,
      'yirmidort': 24,
      'yirmibes': 25,
      'yirmialti': 26,
      'yirmiyedi': 27,
      'yirmisekiz': 28,
      'yirmidokuz': 29,
      'otuz': 30,
      'kirk': 40,
      'elli': 50,
    };

    void spokenClock(
      Map<String, int> forms,
      String ending,
      String verb,
      bool before,
    ) {
      final numeral = r"\d{1,2}\s*'?\s*" + ending;
      final hourPart =
          '(${forms.keys.map((f) => f.replaceAll(' ', r'\s*')).join('|')}|$numeral)';
      final minPart = '(?:$_ceyrek|$_numWord|\\d{1,2})';
      final pattern =
          '(?:(?:bu\\s*)?($_period)\\s+)?(?:$_saat)?$hourPart\\s+($minPart)(?:\\s*$_minuteUnit)?\\s+$verb';
      scan(pattern, (m) {
        if (m[0]!.startsWith('bu')) setDay(_make(ref.year, ref.month, ref.day));
        final hourToken = m[2]!;
        final h = int.tryParse(hourToken) ??
            forms[hourToken] ??
            forms[hourToken.replaceAll(RegExp(r'\s+'), '')];
        final minStr = m[3]!;
        if (h == null) {
          issue = 'Saat geçersiz.';
          return;
        }
        final minutes = int.tryParse(minStr) ??
            spokenMinuteWords[_ns(minStr)] ??
            _parseNum(minStr);
        if (minutes == null || h > 23 || minutes < 1 || minutes > 59) {
          issue = 'Saat veya dakika geçersiz.';
          return;
        }
        final target = withPeriod(h, m[1]);
        setClock(
          before ? (target + 23) % 24 : target,
          before ? 60 - minutes : minutes,
        );
      });
    }

    spokenClock(accusativeMap, r'(?:yi|yu|i|u)', r'gec(?:e|iyor|iyo)', false);
    spokenClock(dativeMap, r'(?:ye|ya|e|a)', r'(?:kala|var)', true);

    // Spoken locative hours: "dokuzda" / "saat dokuzda".
    final locativeHour =
        _hourWordMap.keys.map((f) => f.replaceAll(' ', r'\s*')).join('|');
    scan('(?:$_saat)?($locativeHour)\\s*(?:da|de|ta|te)(?!$_word)', (m) {
      final token = m[1]!.replaceAll(RegExp(r'\s+'), '');
      final hour = _hourWordMap[token] ?? _hourWordMap[m[1]!];
      if (hour != null) setClock(hour, 0);
    });

    // Standalone spoken dative hour: "dokuza" / "saat dokuza".
    final dativeHour =
        dativeMap.keys.map((f) => f.replaceAll(' ', r'\s*')).join('|');
    scan('(?:$_saat)?($dativeHour)(?:\\s+(?:da|de))?(?!$_word)', (m) {
      final token = m[1]!.replaceAll(RegExp(r'\s+'), '');
      final hour = dativeMap[token] ?? dativeMap[m[1]!];
      if (hour != null) setClock(hour, 0);
    });

    // "akşam 8'de", "bu akşam 8'de", "öğleden sonra 3 buçukta", "tam 9'da"
    // ignore: prefer_interpolation_to_compose_strings
    final periodClock =
        // ignore: prefer_interpolation_to_compose_strings
        '(?:(?:bu\\s*)?($_period)\\s+)?(?:$_saat)?$_finalHour(?:[:.](\\d{2})|\\s*($_bucuk))?'
                r"'\s*(?:da|de|ta|te)" +
            _approx;
    scan(periodClock, (m) {
      if (m[0]!.startsWith('bu')) setDay(_make(ref.year, ref.month, ref.day));
      readTime(m);
    });

    // "akşam 8", "bu akşam 8", "yarın 9 buçuk", "sabah saat 7" (ek olmadan dönem + saat)
    scan(
      '(?:bu\\s*)?($_period)\\s+(?:$_saat)?$_finalHour(?:[:.](\\d{2})|\\s*($_bucuk))?$_locTight$_approx',
      (m) {
        if (m[0]!.startsWith('bu')) setDay(_make(ref.year, ref.month, ref.day));
        readTime(m);
      },
    );

    // Tarih sonrasında nokta/virgüllü saat varsa aşağıdaki yakın-saat taraması kullanılır.
    if (day != null && clock == null) {
      for (final s in spans) {
        // Ham metinde s.end'den itibaren nokta/virgüllü saat arayalım, sonra _fold ile yakalayalım
        final tail = _fold(rawText.substring(s.end));
        final dotTime = RegExp(
          r"^[\s,;]+(?:saat\s+|sa\.?\s*|st\.?\s*)?(\d{1,2})[.,](\d{2})(?!\d)(?:'?\s*(?:da|de|ta|te))?(?!" +
              _word +
              r')',
          unicode: true,
        ).firstMatch(tail.text);
        if (dotTime != null) {
          final rStart = s.end + tail.map[dotTime.start];
          final rEnd = s.end + tail.map[dotTime.end];
          if (spans.any((sp) => sp.start < rEnd && rStart < sp.end)) continue;
          spans.add(NoteSpan(rStart, rEnd, rawText.substring(rStart, rEnd)));
          setClock(int.parse(dotTime[1]!), int.parse(dotTime[2]!));
          break;
        }
      }
    }

    // "yarın 14 buçuk", "15 Aralık 8'de" (sayısal saat + birim koruması)
    scan(
      '(?:$_saat)?(\\d{1,2})\\s*($_bucuk)(?!\\s*(?:kilo|gram|gr|kg|litre|lt|metre|m|cm|mm|tl|lira|saat|dakika|dk|gun|hafta|ay|yil|porsiyon|bardak|paket|adet)\\b)',
      (m) => setClock(int.parse(m[1]!), 30),
    );

    // Yalın "öğlen" / "öğleyin" / "oylen" 12:00 demektir; "öğle yemeği" gibi adları koru.
    scan(
      r'(?:ogle(?:n|yin)?|oylen|oyleyin|ogln|oglyn)(?!\s+(?:yemeg|aras|tatil|uyku))',
      (_) => setClock(12, 0),
    );

    // "akşam yemeği", "öğle arası", "sabah sporu", "gece yürüyüşü" birer addır, saat beklemez.
    scan(
      '(?:bu\\s*)?(?:$_period)(?!\\s+(?:yemeg|kahvalti|aras|tatil|uyku|sporu|yuruyusu))',
      (m) {
        if (m[0]!.startsWith('bu')) setDay(_make(ref.year, ref.month, ref.day));
        if (repeatDays == null) {
          issue = 'Günün bölümü belirtilmiş. Saati yazın.';
        }
      },
    );

    // "her ..." tek başına da tekrardır; "günde bir" gibi sıklıklar ise yalnız notta zaman ifadesi varsa incelemeye düşürür.
    final repeats = _repeat.allMatches(input).toList();
    final strongRepeat = repeats.any((m) => m[1] != null);
    final unsupportedRepeat = repeatDays == null && repeatIssue == null;
    if (unsupportedRepeat &&
        (strongRepeat ||
            (spans.isNotEmpty &&
                (repeats.isNotEmpty ||
                    spans.any(
                      (s) => RegExp(
                        r'\bher\s*(?:(?:hafta|gun|hft|ay|yil)\s+)?$',
                      ).hasMatch(_fold(rawText.substring(0, s.start)).text),
                    ))))) {
      repeatIssue = 'quickNote.repeatUnsupported';
    }
    for (final m in repeats) {
      final rStart = fMap[m.start], rEnd = fMap[m.end];
      spans.removeWhere((s) => s.start < rEnd && rStart < s.end);
      spans.add(NoteSpan(rStart, rEnd, rawText.substring(rStart, rEnd)));
    }

    issue ??= repeatIssue;

    spans.sort((a, b) => a.start.compareTo(b.start));
    if (spans.isEmpty) {
      return ChronoParsingResult._(
        rawText,
        rawText,
        null,
        false,
        ParseStatus.plain,
        [],
        null,
      );
    }

    final base = day ?? ref, time = clock;
    var dailyFallback = false;
    var assumedTime = false;
    final fallbackTime = day == null ? (0, 0) : defaultTime;
    var result = elapsed ??
        _make(
          base.year,
          base.month,
          base.day,
          time?.$1 ?? fallbackTime.$1,
          time?.$2 ?? fallbackTime.$2,
        );
    if (repeatDays != null && elapsed == null) {
      final hour = time?.$1 ?? defaultTime.$1;
      final minute = time?.$2 ?? defaultTime.$2;
      assumedTime = time == null;
      if (repeatDays.contains(-1)) {
        result = _make(ref.year, ref.month, ref.day, hour, minute);
        if (!result.isAfter(ref)) {
          result = _make(ref.year, ref.month, ref.day + 1, hour, minute);
        }
        dailyFallback = true;
      } else if (repeatDays.contains(-2) && repeatMonthlyDay != null) {
        DateTime inMonth(int year, int month) {
          final lastDay = _make(year, month + 1, 0).day;
          return _make(
            year,
            month,
            repeatMonthlyDay!.clamp(1, lastDay),
            hour,
            minute,
          );
        }

        result = inMonth(ref.year, ref.month);
        if (!result.isAfter(ref)) result = inMonth(ref.year, ref.month + 1);
      } else if (repeatDays.isNotEmpty) {
        for (var offset = 0; offset <= 7; offset++) {
          final candidate = _make(
            ref.year,
            ref.month,
            ref.day + offset,
            hour,
            minute,
          );
          if (repeatDays.contains(candidate.weekday - 1) &&
              candidate.isAfter(ref)) {
            result = candidate;
            break;
          }
        }
      }
    }
    if (repeatDays == null && day != null && result.isBefore(ref)) {
      result = nextDailyReminder(refDate: ref, time: defaultTime);
      dailyFallback = true;
    }
    if (repeatDays == null && day == null && clock != null && elapsed == null) {
      dailyFallback = true;
    }
    if (repeatDays == null && day == null && result.isBefore(ref)) {
      result = _make(
        ref.year,
        ref.month,
        ref.day + 1,
        time?.$1 ?? 0,
        time?.$2 ?? 0,
      );
    }
    if (!dailyFallback &&
        time != null &&
        (result.hour != time.$1 || result.minute != time.$2)) {
      issue = 'Seçilen yerel saat geçersiz.';
    }
    if (issue != null) {
      return ChronoParsingResult._(
        rawText,
        rawText,
        null,
        false,
        ParseStatus.review,
        spans,
        issue,
        repeatDays: repeatDays,
        monthlyDay: repeatMonthlyDay,
        assumedTime: assumedTime,
        hasExplicitDate: day != null,
      );
    }

    // Yalnız silme noktasındaki yatay boşluğu düzelt. Notun satırlarını koru.
    var content = rawText;
    for (final span in spans.reversed) {
      if (dailyRepeatSpans.any((s) => s.$1 < span.end && span.start < s.$2)) {
        continue;
      }
      final left = content.substring(0, span.start),
          right = content.substring(span.end);
      content = left.endsWith(' ') && right.startsWith(' ')
          ? left + right.trimLeftSpaces()
          : left + right;
    }
    return ChronoParsingResult._(
      rawText,
      content.trim(),
      result,
      time != null,
      ParseStatus.scheduled,
      spans,
      null,
      isDaily: dailyFallback,
      repeatDays: repeatDays,
      monthlyDay: repeatMonthlyDay,
      assumedTime: assumedTime,
      hasExplicitDate: day != null,
    );
  }
}

extension on String {
  String trimLeftSpaces() => replaceFirst(RegExp(r'^ +'), '');
}
