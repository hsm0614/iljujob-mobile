/// 서버가 확인해 준 날짜별 사실만 읽는다(12-25 #2265). 자료가 없으면 null — 화면은 옛 표시로 두고 추측하지 않는다.
typedef WorkDay = ({String date, String status});

/// 공고 하루의 인원. needed·remaining은 공고에 하루 인원이 분명할 때만 온다
typedef HiringDay = ({String date, int? needed, int confirmed, int pending, int? remaining});

const hiredDayStatus = {'accepted', 'scheduled', 'day_before_confirmed', 'day_of_confirmed', 'checked_in', 'completed'};

String _ymd(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
bool isUpcomingDay(String date, {DateTime? now}) => date.compareTo(_ymd(now ?? DateTime.now())) >= 0;

String _date(Object? v) {
  final s = '${v ?? ''}';
  return s.length >= 10 && DateTime.tryParse(s.substring(0, 10)) != null ? s.substring(0, 10) : '';
}

List<WorkDay>? parseWorkDays(Object? raw) => raw is! List
    ? null
    : ([
        for (final d in raw.whereType<Map>())
          if (_date(d['date']).isNotEmpty) (date: _date(d['date']), status: '${d['status'] ?? ''}'),
      ]..sort((a, b) => a.date.compareTo(b.date)));

List<HiringDay>? parseHiringDays(Object? raw) {
  if (raw is! List) return null;
  int? n(Object? v) => v is num ? v.toInt() : null;
  return [
    for (final d in raw.whereType<Map>())
      if (_date(d['date']).isNotEmpty)
        (date: _date(d['date']), needed: n(d['needed']), confirmed: n(d['confirmed']) ?? 0, pending: n(d['pending']) ?? 0, remaining: n(d['remaining'])),
  ]..sort((a, b) => a.date.compareTo(b.date));
}

String shortDay(String raw) {
  final d = DateTime.tryParse(raw.split('T').first);
  return d == null ? raw : '${d.month}/${d.day}(${'월화수목금토일'[d.weekday - 1]})';
}

/// 앞으로의 확정한 날과 답을 기다리는 날. 지난 날·거절·취소는 뺀다
({List<String> hired, List<String> open}) splitWorkDays(List<WorkDay>? days, {DateTime? now}) {
  final up = (days ?? const <WorkDay>[]).where((d) => isUpcomingDay(d.date, now: now));
  return (
    hired: [for (final d in up) if (hiredDayStatus.contains(d.status)) d.date],
    open: [for (final d in up) if (d.status == 'proposed') d.date],
  );
}

/// '1/16(토) 확정 · 1/17(일) 답할 날'. 앞으로 남은 날이 없으면 null. 하루뿐이면 여러 날 공고([many])에서만 어느 날인지 적는다
String? dayStatusLine(List<WorkDay>? days, {required bool isWorker, bool many = false, DateTime? now}) {
  if ((days?.length ?? 0) < (many ? 1 : 2)) return null;
  final s = splitWorkDays(days, now: now);
  String some(List<String> d) => d.length > 3 ? '${shortDay(d.first)} 외 ${d.length - 1}일' : d.map(shortDay).join('·');
  final parts = [
    if (s.hired.isNotEmpty) '${some(s.hired)} 확정',
    if (s.open.isNotEmpty) '${some(s.open)} ${isWorker ? '답할 날' : '답변 대기'}',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// '2명 중 1명 확정 · 1명 답변 대기'. 답변 대기는 자리를 채우지 않는다
String hiringDayLine(HiringDay d) => [
  d.needed != null ? '${d.needed}명 중 ${d.confirmed}명 확정' : d.confirmed > 0 ? '${d.confirmed}명 확정' : '아직 확정 없음',
  if (d.pending > 0) '${d.pending}명 답변 대기',
].join(' · ');
