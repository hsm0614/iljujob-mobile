/// 알바생 홈의 검색·근무일·조건 규칙. 목록, 시트 안 개수, 0건 안내가 모두 [HomeFilter.matches] 하나로 센다.
library;

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../data/models/job.dart';
import 'pay_display.dart';

const _dows = '월화수목금토일';

/// 한국 달력의 날짜(시각 없음). 공고 날짜는 한국 자정을 UTC로 들고 있어 9시간을 더해 읽고,
/// 사람이 고른 날짜(UTC가 아닌 값)는 적힌 연·월·일 그대로 쓴다 — 휴대폰 시간대와 상관없이 같은 날
DateTime kstDay(DateTime d) {
  final k = d.isUtc ? d.add(const Duration(hours: 9)) : d;
  return DateTime(k.year, k.month, k.day);
}

DateTime? _start(Job j) => j.startDate == null ? null : kstDay(j.startDate!);
DateTime? _end(Job j) => j.endDate == null ? null : kstDay(j.endDate!);

/// 공고에 적힌 반복 요일(월=1 … 일=7). '협의: …'와 빈 값은 비어 있다
Set<int> jobWeekdays(Job j) {
  if (j.postingDays case final dates?) return dates.pattern.weekdays;
  final raw = (j.weekdays ?? '').trim();
  if (raw.startsWith('협의')) return const {};
  return {
    for (final p in raw.split(','))
      if (p.trim().replaceFirst(RegExp(r'요일$'), '') case final w when w.length == 1 && _dows.contains(w))
        _dows.indexOf(w) + 1,
  };
}

/// 날짜가 하루로 정해진 공고. 며칠짜리·매주·협의는 아니다
bool isOneDayJob(Job j) =>
    j.startDate != null &&
    (j.weekdays ?? '').trim().isEmpty &&
    _start(j) == (_end(j) ?? _start(j));

/// 요일·날짜를 사장님과 정하는 공고
bool isTalkJob(Job j) =>
    jobWeekdays(j).isEmpty && (j.startDate == null || (j.weekdays ?? '').trim().startsWith('협의'));

/// 업종 표기가 두 가지('행사스태프' / '이벤트·행사 > 행사스태프')라 마지막 이름으로 맞춘다
String leafCategory(String c) => c.split('>').last.trim();

/// [now]는 지금 시각. 카드의 '언제'. '오늘 하루' · '1월 2일(토) 하루' · '1월 2일(토) ~ 3일(일)' · '매주 토요일' · '날짜 협의'
String jobScheduleText(Job j, DateTime now) {
  if (j.postingDays case final schedule?) return schedule.shortLabel;
  final days = jobWeekdays(j);
  if (days.isNotEmpty) {
    if (days.length == 1) return '매주 ${_dows[days.first - 1]}요일';
    final w = formatWeekdays(j.weekdays, short: true)!;
    return w == '매일' ? w : '매주 $w';
  }
  final talk = formatWeekdays(j.weekdays, short: true); // '주 3회 이상' · '요일 협의'
  if (j.startDate == null) return (talk ?? '').isEmpty ? '날짜 협의' : talk!;
  final dates = formatWorkDays(_start(j), _end(j), null)!;
  if (!isOneDayJob(j)) return [if ((talk ?? '').isNotEmpty) talk!, dates].join(' · ');
  final today = kstDay(now.toUtc()), day = _start(j);
  final tomorrow = DateTime(today.year, today.month, today.day + 1);
  return '${day == today ? '오늘' : day == tomorrow ? '내일' : dates} 하루';
}

enum DayKind { any, oneDay, date, weekly, talk }

/// 근무일 조건 하나. [DayKind.date]는 그날 일하는 며칠짜리 공고도 포함하고, [DayKind.oneDay]는 하루짜리만
@immutable
class DayFilter {
  final DayKind kind;
  final DateTime? date;
  final int? weekday;

  static const any = DayFilter._(DayKind.any);
  static const talk = DayFilter._(DayKind.talk);
  const DayFilter._(this.kind, {this.date, this.weekday});
  const DayFilter.oneDay([DateTime? date]) : this._(DayKind.oneDay, date: date);
  const DayFilter.date(DateTime date) : this._(DayKind.date, date: date);
  const DayFilter.weekly([int? weekday]) : this._(DayKind.weekly, weekday: weekday);

  bool matches(Job j) {
    final days = jobWeekdays(j);
    bool onDate() =>
        j.postingDays?.contains(date!) ??
        (worksOn(_start(j), _end(j), date!) && (days.isEmpty || days.contains(date!.weekday)));
    return switch (kind) {
      DayKind.any => true,
      DayKind.oneDay =>
        (isOneDayJob(j) || j.postingDays?.allRequired == false) &&
            (date == null || onDate()),
      DayKind.date => onDate(),
      DayKind.weekly => weekday == null ? days.isNotEmpty : days.contains(weekday),
      DayKind.talk => isTalkJob(j),
    };
  }

  String get label => switch (kind) {
    DayKind.any => '전체 일정',
    DayKind.oneDay => date == null ? '하루만' : '${formatWorkDays(date, null, null)} 하루',
    DayKind.date => formatWorkDays(date, null, null)!,
    DayKind.weekly => weekday == null ? '매주 반복' : '매주 ${_dows[weekday! - 1]}요일',
    DayKind.talk => '날짜 협의',
  };

  /// 칩에 넣는 짧은 말
  String get chip => switch (kind) {
    DayKind.any => '근무일',
    DayKind.weekly when weekday != null => '매주 ${_dows[weekday! - 1]}',
    DayKind.date || DayKind.oneDay when date != null =>
      '${date!.month}/${date!.day}(${_dows[date!.weekday - 1]})',
    _ => label,
  };

  @override
  bool operator ==(Object other) =>
      other is DayFilter && other.kind == kind && other.date == date && other.weekday == weekday;
  @override
  int get hashCode => Object.hash(kind, date, weekday);
}

enum FilterPart { sameDay, wage, pay, category, query, day }

@immutable
class HomeFilter {
  final String query;
  final DayFilter day;
  final bool sameDay;
  final Set<String> pay; // 시급·일급·주급·월급
  final Set<String> category; // 업종 끝 이름
  final int minWage; // 0이면 제한 없음. 시급 공고에만 건다(일급은 몇 시간인지 몰라 환산하지 않는다)

  const HomeFilter({
    this.query = '',
    this.day = DayFilter.any,
    this.sameDay = false,
    this.pay = const {},
    this.category = const {},
    this.minWage = 0,
  });

  HomeFilter copyWith({
    String? query,
    DayFilter? day,
    bool? sameDay,
    Set<String>? pay,
    Set<String>? category,
    int? minWage,
  }) => HomeFilter(
    query: query ?? this.query,
    day: day ?? this.day,
    sameDay: sameDay ?? this.sameDay,
    pay: pay ?? this.pay,
    category: category ?? this.category,
    minWage: minWage ?? this.minWage,
  );

  /// 누구나 붙이는 말은 공고에 안 적혀 있어도 결과를 비우지 않게 뺀다
  static const _filler = {'알바', '아르바이트', '일자리', '공고'};
  List<String> get _words => query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !_filler.contains(w))
      .toList();

  bool matches(Job j) {
    if (!day.matches(j)) return false;
    if (sameDay && !j.isSameDayPay) return false;
    if (pay.isNotEmpty && !pay.contains(j.payType)) return false;
    if (category.isNotEmpty && !category.any(j.categoryTerms.contains)) return false;
    if (minWage > 0 &&
        (j.payType != '시급' || (int.tryParse(j.pay.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0) < minWage)) {
      return false;
    }
    final words = _words;
    if (words.isEmpty) return true;
    // 추가 근무지도 본다 — 대표 주소만 보면 '고양'으로 찾을 때 여러 곳 공고를 못 만난다
    final text = [
      j.title,
      j.company ?? '',
      j.location,
      j.locationCity,
      for (final l in j.locations) ...[l.address, l.locationCity ?? ''],
      j.category,
      ...j.categoryTerms,
      j.description ?? '',
    ].join('\n').toLowerCase();
    final joined = text.replaceAll(' ', ''); // '오후의빵집'처럼 붙여 써도 찾는다
    return words.every((w) => text.contains(w) || joined.contains(w));
  }

  int count(Iterable<Job> jobs) => jobs.where(matches).length;

  List<FilterPart> get parts => [
    if (sameDay) FilterPart.sameDay,
    if (minWage > 0) FilterPart.wage,
    if (pay.isNotEmpty) FilterPart.pay,
    if (category.isNotEmpty) FilterPart.category,
    if (query.trim().isNotEmpty) FilterPart.query,
    if (day != DayFilter.any) FilterPart.day,
  ];

  String partLabel(FilterPart p) {
    String set(Set<String> s) => s.length <= 2 ? s.join(' 또는 ') : '${s.first} 외 ${s.length - 1}개';
    return switch (p) {
      FilterPart.sameDay => '당일지급',
      FilterPart.wage => wageLabel(minWage),
      FilterPart.pay => set(pay),
      FilterPart.category => set(category),
      FilterPart.query => '검색어 ‘${query.trim()}’',
      FilterPart.day => day.label,
    };
  }

  HomeFilter without(Iterable<FilterPart> p) => HomeFilter(
    query: p.contains(FilterPart.query) ? '' : query,
    day: p.contains(FilterPart.day) ? DayFilter.any : day,
    sameDay: !p.contains(FilterPart.sameDay) && sameDay,
    pay: p.contains(FilterPart.pay) ? const {} : pay,
    category: p.contains(FilterPart.category) ? const {} : category,
    minWage: p.contains(FilterPart.wage) ? 0 : minWage,
  );
}

String wageLabel(int wage) => '시급 ${NumberFormat('#,###').format(wage)}원 이상';

typedef WayOut = ({String label, int parts, HomeFilter filter, int count});

/// 0건일 때 '무엇을 풀면 몇 개'. 가장 적게 푸는 조합만(하나로 되면 하나, 안 되면 둘…), 최대 4개
List<WayOut> waysOut(Iterable<Job> jobs, HomeFilter f) {
  final parts = f.parts;
  for (var size = 1; size <= parts.length; size++) {
    final out = <WayOut>[];
    for (var bits = 1; bits < 1 << parts.length; bits++) {
      final drop = [
        for (var i = 0; i < parts.length; i++)
          if (bits & (1 << i) != 0) parts[i],
      ];
      if (drop.length != size) continue;
      final next = f.without(drop);
      final n = next.count(jobs);
      if (n > 0) out.add((label: '${drop.map(f.partLabel).join(' + ')} 해제', parts: size, filter: next, count: n));
    }
    if (out.isNotEmpty) return out.take(4).toList();
  }
  return const [];
}

/// 검색어 속 날짜 말. [rest]는 날짜를 뺀 나머지 검색어, [options]는 고를 수 있는 근무일
typedef DayPhrase = ({String word, String rest, List<DayFilter> options});

final _phrase = RegExp(
  r'(?<=^|\s)(?:'
  r'(?:(?<y>20\d\d)\s*[년./-]\s*)?(?<m>0?[1-9]|1[0-2])\s*[월./-]\s*(?<d>0?[1-9]|[12]\d|3[01])\s*일?(?:\s*\([월화수목금토일]\))?'
  r'|(?:(?<pre>이번|다음|매)(?<preweek>\s*주)?\s*)?(?<dow>[월화수목금토일](?:요일|욜)|주말|평일)'
  r'|(?<week>이번|다음)(?<weekju>\s*주)?'
  r'|(?<rel>오늘|내일|모레)'
  r'|(?<one>하루)'
  r'|(?<talk>(?:날짜|요일|일정)\s*협의)'
  r'|(?<every>매주)'
  r')(?<tail>마다|날|에만|에는|에|만)?(?=\s|$)',
);

/// '토요일 카페'·'카페 매주 토요일'·'1월 2일 하루'처럼 어순과 상관없이 날짜 말을 찾는다. 없으면 null
DayPhrase? parseDayPhrase(String query, DateTime now) {
  final today = kstDay(now.toUtc());
  DateTime plus(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
  final fixed = <DateTime>{};
  final dows = <int>{};
  final words = <String>[];
  String? week; // 이번·다음
  var calendarWeek = false, hasFixed = false, weekly = false, once = false, talk = false;

  final matches = _phrase.allMatches(query).toList();
  for (final m in matches) {
    if (m.namedGroup('m') case final mm?) {
      hasFixed = true;
      final month = int.parse(mm), day = int.parse(m.namedGroup('d')!);
      final year = int.tryParse(m.namedGroup('y') ?? '');
      var d = DateTime(year ?? today.year, month, day);
      if (year == null && d.isBefore(today)) d = DateTime(today.year + 1, month, day);
      if (d.month == month && !d.isBefore(today)) fixed.add(d); // 2월 30일·지난 날짜는 고를 게 없다
    }
    if (m.namedGroup('dow') case final w?) {
      switch (w) {
        case '주말':
          dows.addAll({6, 7});
          calendarWeek = true; // '이번 주말'은 이번 주의 토·일
          words.add(w);
        case '평일':
          dows.addAll({1, 2, 3, 4, 5});
          words.add(w);
        default:
          dows.add(_dows.indexOf(w[0]) + 1);
          words.add('${w[0]}요일');
      }
      final pre = m.namedGroup('pre');
      if (pre == '매') {
        weekly = true;
      } else if (pre != null) {
        week = pre;
        if (m.namedGroup('preweek') != null) calendarWeek = true;
      }
    }
    if (m.namedGroup('week') case final w?) {
      week = w;
      if (m.namedGroup('weekju') != null) calendarWeek = true;
    }
    if (m.namedGroup('rel') case final r?) {
      hasFixed = true;
      fixed.add(plus(today, const ['오늘', '내일', '모레'].indexOf(r)));
    }
    if (m.namedGroup('one') != null) once = true;
    if (m.namedGroup('talk') != null) talk = true;
    if (m.namedGroup('every') != null || m.namedGroup('tail') == '마다') weekly = true;
  }
  // '이번'·'다음'만 있으면 날짜 말로 보지 않는다('다음 카페')
  if (!hasFixed && dows.isEmpty && !weekly && !once && !talk && !(week != null && calendarWeek)) return null;

  final rest = query.replaceAll(_phrase, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final sorted = dows.toList()..sort();
  final monday = plus(today, 1 - today.weekday);
  final (DateTime from, DateTime to) = switch (week) {
    '다음' => (plus(monday, 7), plus(monday, 13)),
    '이번' when calendarWeek => (today, plus(monday, 6)),
    '이번' => (today, plus(today, 6)), // 일요일에 '이번 토요일'은 다가오는 토요일
    _ => (today, plus(today, 13)),
  };
  final range = [for (var d = from; !d.isAfter(to); d = plus(d, 1)) d];

  final Iterable<DateTime> dates;
  if (hasFixed) {
    dates = fixed.where((d) => dows.isEmpty || dows.contains(d.weekday));
  } else if (dows.isNotEmpty || week != null) {
    dates = range.where((d) => dows.isEmpty || dows.contains(d.weekday));
  } else {
    dates = const [];
  }
  final List<DayFilter> options;
  if (talk) {
    options = const [DayFilter.talk];
  } else if (weekly) {
    options = hasFixed
        ? const [] // '매주 1월 2일'은 없는 일정
        : dows.isEmpty
        ? [const DayFilter.weekly(), for (var i = 1; i <= 7; i++) DayFilter.weekly(i)]
        : [for (final d in sorted) DayFilter.weekly(d)];
  } else if (once) {
    options = hasFixed || dows.isNotEmpty || week != null
        ? [for (final d in dates) DayFilter.oneDay(d)]
        : const [DayFilter.oneDay()];
  } else {
    options = [
      for (final d in dates) DayFilter.date(d),
      if (!hasFixed && week == null) for (final d in sorted) DayFilter.weekly(d),
    ];
  }
  return (word: words.isEmpty ? '원하는' : words.toSet().join('·'), rest: rest, options: options);
}
