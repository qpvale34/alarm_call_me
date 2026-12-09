import 'package:clock_analog/utils/chrono_turkish_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ref = DateTime(2026, 12, 1, 9, 0);

  test('uses a configured fallback hour and minute across schedules', () {
    const time = (16, 45);
    DateTime? parse(String text) =>
        ChronoTurkishParser(text, refDate: ref, defaultTime: time).parse().date;

    expect(parse('yarın faturayı öde'), DateTime(2026, 12, 2, 16, 45));
    expect(parse('dün faturayı öde'), DateTime(2026, 12, 1, 16, 45));
    expect(parse('her gün faturayı öde'), DateTime(2026, 12, 1, 16, 45));
    expect(parse('her salı faturayı öde'), DateTime(2026, 12, 1, 16, 45));
    expect(
        parse('yarın saat 11:25 faturayı öde'), DateTime(2026, 12, 2, 11, 25));
    expect(
      ChronoTurkishParser.nextDailyReminder(
        refDate: DateTime(2026, 12, 1, 16, 45),
        time: time,
      ),
      DateTime(2026, 12, 2, 16, 45),
    );
  });

  test('early night hours stay before noon', () {
    final result = ChronoTurkishParser(
      "yarın gece 2'de uçuş",
      refDate: ref,
    ).parse();
    expect(result.date, DateTime(2026, 12, 2, 2));
  });

  test('parses Turkish relative dates and derives a clean title', () {
    final result = ChronoTurkishParser(
      'yarın saat 10\'da market alışverişi yap',
      refDate: ref,
    ).parse();

    expect(result.status, ParseStatus.scheduled);
    expect(result.date, DateTime(2026, 12, 2, 10));
    expect(result.hasTime, isTrue);
    expect(result.cleanContent, 'market alışverişi yap');
    expect(result.derivedTitle, 'market alışverişi yap');
  });

  test('keeps undated daily note plain and title-safe', () {
    final result = ChronoTurkishParser('Günlük plan: su iç').parse();

    expect(result.status, ParseStatus.plain);
    expect(result.date, isNull);
    expect(result.cleanContent, 'Günlük plan: su iç');
    expect(result.derivedTitle, 'Günlük plan: su iç');
  });

  test('handles ten past and undated daily examples', () {
    const examples = <String>[
      'dün toplantı notlarını gözden geçir',
      'evvelsi gün faturayı kontrol et',
      'geçen salı raporu gönder',
      'geçen hafta pazartesi arşivi düzenle',
      'bugün günlük yaz',
      'günlük plan: yürüyüş yap',
      'alışveriş listesi: süt al',
      'not: kitap oku',
      'hatırlatma olmadan fikir taslağı',
      'bugün yapılacaklar listesi',
    ];

    for (final text in examples) {
      final result = ChronoTurkishParser(text, refDate: ref).parse();
      expect(result.derivedTitle, isNotEmpty, reason: text);
      expect(result.cleanContent, isNotEmpty, reason: text);
    }

    final past = ChronoTurkishParser(
      'dün toplantı notlarını gözden geçir',
      refDate: ref,
    ).parse();
    expect(past.isDaily, isTrue);
    expect(past.date, DateTime(2026, 12, 1, 10));
    expect(past.cleanContent, 'toplantı notlarını gözden geçir');

    expect(
      ChronoTurkishParser.defaultDailyTen(DateTime(2026, 12, 1, 11)),
      DateTime(2026, 12, 2, 10),
    );

    final timeOnly = ChronoTurkishParser(
      'saat 8\'de ara',
      refDate: ref,
    ).parse();
    expect(timeOnly.isDaily, isTrue);
    expect(timeOnly.date, DateTime(2026, 12, 2, 8));

    final relative = ChronoTurkishParser(
      '2 saat sonra ara',
      refDate: ref,
    ).parse();
    expect(relative.isDaily, isFalse);
    expect(relative.date, DateTime(2026, 12, 1, 11));
  });

  test('normalizes past dates and preserves 10:00 boundary semantics', () {
    final beforeTen = ChronoTurkishParser(
      'saat 8\'de not al',
      refDate: DateTime(2026, 12, 1, 9, 59),
    ).parse();
    expect(beforeTen.date, DateTime(2026, 12, 2, 8));

    final afterTen = ChronoTurkishParser(
      'saat 8\'de not al',
      refDate: DateTime(2026, 12, 1, 10, 1),
    ).parse();
    expect(afterTen.date, DateTime(2026, 12, 2, 8));

    final pastAbsolute = ChronoTurkishParser(
      '2025-01-01 arşive bak',
      refDate: DateTime(2026, 12, 1, 9),
    ).parse();
    expect(pastAbsolute.isDaily, isTrue);
    expect(pastAbsolute.date, DateTime(2026, 12, 1, 10));
    expect(pastAbsolute.cleanContent, 'arşive bak');
  });

  test('parses tomorrow hour with non-zero minutes', () {
    final result = ChronoTurkishParser(
      'Yarın saat 10:25 faturayı öde',
      refDate: DateTime(2026, 12, 1, 9),
    ).parse();

    expect(result.date, DateTime(2026, 12, 2, 10, 25));
    expect(result.hasTime, isTrue);
    expect(result.cleanContent, 'faturayı öde');
  });

  test('accepts saat-prefixed digital and spoken clock forms once', () {
    for (final input in const [
      'yarın saat 10.00 faturayı öde',
      'yarın saat 10:00 faturayı öde',
      'yarın saat on faturayı öde',
    ]) {
      final result = ChronoTurkishParser(
        input,
        refDate: DateTime(2026, 12, 1, 8),
      ).parse();
      expect(result.status, ParseStatus.scheduled, reason: input);
      expect(result.reason, isNull, reason: input);
      expect(result.date, DateTime(2026, 12, 2, 10), reason: input);
      expect(result.hasTime, isTrue, reason: input);
    }

    final exactInput = ChronoTurkishParser(
      'saat 10.00 faturayı öde',
      refDate: ref,
    ).parse();
    expect(exactInput.status, ParseStatus.scheduled);
    expect(exactInput.reason, isNull);
    expect(exactInput.date, DateTime(2026, 12, 1, 10));
  });

  test('parses colloquial Turkish clock suffix forms', () {
    for (final input in const [
      'dokuzda not al',
      'dokuza not al',
      '9 a not al',
      '9a not al',
      '9da not al',
      '9 da not al',
      'saat 09.00 not al',
      '09.00 not al',
      'saat dokuzda not al',
      'saat dokuza da not al',
      'saat 9 a not al',
      'saat 9a not al',
      'saat 9da not al',
      'saat 9 da not al',
    ]) {
      final result = ChronoTurkishParser(
        input,
        refDate: DateTime(2026, 12, 1, 8),
      ).parse();
      expect(result.hasTime, isTrue, reason: input);
      expect(result.status, ParseStatus.scheduled, reason: input);
      expect(result.cleanContent, 'not al', reason: input);

      final dated = ChronoTurkishParser(
        'yarın $input',
        refDate: DateTime(2026, 12, 1, 8),
      ).parse();
      expect(dated.date?.hour, 9, reason: input);
    }
  });

  test('morning and evening plural terms mean daily repetition', () {
    for (final input in const ['sabahları 9da su iç', 'akşamları 9da su iç']) {
      final result = ChronoTurkishParser(input, refDate: ref).parse();
      expect(result.repeatDays, const [-1], reason: input);
      expect(result.date?.hour, 9, reason: input);
      expect(result.status, ParseStatus.scheduled, reason: input);
    }
    final withoutTime = ChronoTurkishParser(
      'sabahları su iç',
      refDate: ref,
    ).parse();
    expect(withoutTime.repeatDays, const [-1]);
    expect(withoutTime.assumedTime, isTrue);

    final datedDaily = ChronoTurkishParser(
      'yarın sabahları 9da su iç',
      refDate: ref,
    ).parse();
    expect(datedDaily.hasExplicitDate, isTrue);
    expect(datedDaily.date?.hour, 9);
  });

  test("parses yarın saat 9.00'da as one date and one clock", () {
    final result = ChronoTurkishParser(
      " yarın saat 9.00'da maç var ",
      refDate: DateTime(2026, 12, 1, 8),
    ).parse();

    expect(result.status, ParseStatus.scheduled);
    expect(result.reason, isNull);
    expect(result.date, DateTime(2026, 12, 2, 9));
    expect(result.cleanContent, 'maç var');
  });

  test('maps supported natural repeats to the app repeat model', () {
    final daily = ChronoTurkishParser(
      "her gün saat 9.00'da su iç",
      refDate: DateTime(2026, 12, 1, 8),
    ).parse();
    expect(daily.status, ParseStatus.scheduled);
    expect(daily.repeatDays, const [-1]);
    expect(daily.date, DateTime(2026, 12, 1, 9));
    expect(daily.cleanContent, 'her gün su iç');

    final joinedDaily = ChronoTurkishParser(
      "hergün saat 9'da su iç",
      refDate: DateTime(2026, 12, 1, 8),
    ).parse();
    expect(joinedDaily.status, ParseStatus.scheduled);
    expect(joinedDaily.repeatDays, const [-1]);

    final monday = ChronoTurkishParser(
      "her pazartesi saat 9'da maç var",
      refDate: DateTime(2026, 12, 1, 8),
    ).parse();
    expect(monday.status, ParseStatus.scheduled);
    expect(monday.repeatDays, const [0]);
    expect(monday.date, DateTime(2026, 12, 7, 9));

    final weekdays = ChronoTurkishParser(
      "hafta içi saat 9'da toplantı",
      refDate: DateTime(2026, 12, 1, 8),
    ).parse();
    expect(weekdays.status, ParseStatus.scheduled);
    expect(weekdays.repeatDays, const [0, 1, 2, 3, 4]);
    expect(weekdays.date, DateTime(2026, 12, 1, 9));

    final monthly = ChronoTurkishParser(
      "her ayın 15'inde saat 9'da faturayı öde",
      refDate: DateTime(2026, 12, 1, 8),
    ).parse();
    expect(monthly.status, ParseStatus.scheduled);
    expect(monthly.repeatDays, const [-2]);
    expect(monthly.monthlyDay, 15);
    expect(monthly.date, DateTime(2026, 12, 15, 9));
  });

  test('shows repeat defaults and missing information in preview data', () {
    final assumed = ChronoTurkishParser(
      'her gün su iç',
      refDate: DateTime(2026, 12, 1, 8),
    ).parse();
    expect(assumed.status, ParseStatus.scheduled);
    expect(assumed.assumedTime, isTrue);
    expect(assumed.date, DateTime(2026, 12, 1, 10));

    final everyMorning = ChronoTurkishParser(
      'her sabah su iç',
      refDate: DateTime(2026, 12, 1, 8),
    ).parse();
    expect(everyMorning.status, ParseStatus.scheduled);
    expect(everyMorning.repeatDays, const [-1]);
    expect(everyMorning.assumedTime, isTrue);

    final incomplete = ChronoTurkishParser(
      'her hafta saat 9 maç var',
      refDate: DateTime(2026, 12, 1, 8),
    ).parse();
    expect(incomplete.status, ParseStatus.review);
    expect(incomplete.reason, 'quickNote.missingWeekday');
  });

  test('uses 10:00 for a future date without an explicit clock', () {
    final result = ChronoTurkishParser(
      'yarın faturayı öde',
      refDate: ref,
    ).parse();

    expect(result.status, ParseStatus.scheduled);
    expect(result.date, DateTime(2026, 12, 2, 10));
    expect(result.hasTime, isFalse);
  });

  test('parses clock-only times and half-hour duration aliases', () {
    final clock = ChronoTurkishParser(
      '17:00 ara',
      refDate: DateTime(2026, 12, 1, 9),
    ).parse();
    expect(clock.status, ParseStatus.scheduled);
    expect(clock.date, DateTime(2026, 12, 1, 17));
    expect(clock.isDaily, isTrue);

    final duration = ChronoTurkishParser(
      '1 bck saat sonra çık',
      refDate: DateTime(2026, 12, 1, 9),
    ).parse();
    expect(duration.date, DateTime(2026, 12, 1, 10, 30));
    expect(duration.hasTime, isTrue);
  });

  test('parses common mixed and fractional relative durations', () {
    final ref = DateTime(2026, 12, 1, 9, 0);
    for (final input in const [
      'bir buçuk saat sonra ara',
      '1.5 saat sonra ara',
      'bir saat ve on dakika sonra ara',
      'iki saat otuz dk içinde ara',
      '1 bck saat sonra ara',
    ]) {
      final result = ChronoTurkishParser(input, refDate: ref).parse();
      expect(result.status, ParseStatus.scheduled, reason: input);
      expect(result.date, isNotNull, reason: input);
    }
    expect(
      ChronoTurkishParser(
        'bir buçuk saat sonra ara',
        refDate: ref,
      ).parse().date,
      DateTime(2026, 12, 1, 10, 30),
    );
    expect(
      ChronoTurkishParser(
        'bir saat ve on dakika sonra ara',
        refDate: ref,
      ).parse().date,
      DateTime(2026, 12, 1, 10, 10),
    );
  });

  test('daily repeats retain wording and do not require explicit date', () {
    for (final repeat in const [
      'hergun',
      'her gün',
      'hergün',
      'hersabah',
      'her sabah',
      'sabahları',
      'akşamları',
    ]) {
      final result =
          ChronoTurkishParser('$repeat 09:00 su iç', refDate: ref).parse();
      expect(result.status, ParseStatus.scheduled, reason: repeat);
      expect(result.repeatDays, const [-1], reason: repeat);
      expect(result.hasExplicitDate, isFalse, reason: repeat);
      expect(result.cleanContent, contains(repeat), reason: repeat);
      expect(result.date!.hour, 9, reason: repeat);
    }
  });

  test('parses Turkish minute suffixes as relative durations once', () {
    for (final suffix in const [
      'sonra',
      'sonraya',
      'sonrasına',
      'dakikalık',
      'dakikaya'
    ]) {
      final input = suffix == 'sonra' ||
              suffix.startsWith('sonra') ||
              suffix == 'sonrasına'
          ? '10 dakika $suffix bekle'
          : '10 $suffix bekle';
      final result = ChronoTurkishParser(input, refDate: ref).parse();
      expect(result.status, ParseStatus.scheduled, reason: input);
      expect(result.date, DateTime(2026, 12, 1, 9, 10), reason: input);
    }
  });

  test('chrono parsing ignores dates and numbers inside URLs', () {
    const url = 'https://example.com/2026/12/15/09:30';
    final result = ChronoTurkishParser('Bak $url').parse();
    expect(result.status, ParseStatus.plain);
    expect(result.cleanContent, 'Bak $url');
    final repeatWords = ChronoTurkishParser(
      'Bak https://example.com/hergun/pazartesi',
    ).parse();
    expect(repeatWords.repeatDays, isNull);
  });
}
