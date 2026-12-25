import 'package:intl/intl.dart';

bool isNegotiablePayType(String? payType) {
  return (payType ?? '').trim() == '협의';
}

String formatJobPay(
  String? rawPay,
  String? payType, {
  bool includeType = false,
}) {
  final type = (payType ?? '').trim();
  if (isNegotiablePayType(type)) return '급여 협의';

  final onlyNum = (rawPay ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  final n = int.tryParse(onlyNum) ?? 0;
  final amount = n > 0 ? NumberFormat('#,###').format(n) : '0';
  if (!includeType || type.isEmpty) return '$amount원';
  return '$type $amount원';
}

/// '월,화,수,목,금' → '평일', 7일 → '매일', '협의: 주 3회 이상' → '주 3회 이상'. 없으면 null
String? formatWeekdays(String? raw, {bool short = false}) {
  final v = (raw ?? '').trim();
  if (v.isEmpty) return null;
  if (v.startsWith('협의')) {
    final t = v.replaceFirst(RegExp(r'^협의\s*:?\s*'), '').trim();
    // [short] 목록 카드: 사장님이 쓴 긴 설명('주 4일,3개월 이상,월,화,…')이 한 줄을 다 먹어 시간이 잘렸다 → 첫 조각만
    final v2 = short ? t.split(',').first.trim() : t;
    return v2.isEmpty ? '요일 협의' : v2;
  }
  const order = '월화수목금토일';
  final days =
      v.split(',').map((e) => e.trim()).where(order.contains).toSet().toList()
        ..sort((a, b) => order.indexOf(a).compareTo(order.indexOf(b)));
  final joined = days.join();
  if (joined == '월화수목금') return '평일';
  if (joined == order) return '매일';
  if (joined == '토일') return '주말';
  if (days.length >= 3 && order.contains(joined)) {
    return '${days.first}~${days.last}';
  }
  return days.join('·');
}

/// 공고 '지원 조건'(사장님이 등록한 required_certs). '없음'·빈 값·끝 쉼표는 정리, 쉼표 구분은 ' · '로.
/// 설명 본문에서 뽑지 않는다 — 등록 데이터만 쓴다.
String? formatRequirements(String? raw) {
  final parts =
      (raw ?? '')
          .split(RegExp(r'[,，]'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty && e != '없음')
          .toList();
  return parts.isEmpty ? null : parts.join(' · ');
}

/// 게시 시각 → '방금 전' · 'N분 전' · 'N시간 전' · '어제' · 'N일 전' · 'M월 D일'
String formatPostedAgo(DateTime postedUtc, {DateTime? now}) {
  final local = postedUtc.toLocal();
  final n = (now ?? DateTime.now()).toLocal();
  final diff = n.difference(local);
  if (diff.isNegative) return '${local.month}월 ${local.day}일';
  if (diff.inMinutes < 1) return '방금 전';
  if (diff.inMinutes < 60) return '${diff.inMinutes}분 전';
  final days = DateTime(n.year, n.month, n.day)
      .difference(DateTime(local.year, local.month, local.day))
      .inDays;
  if (days == 0) return '${diff.inHours}시간 전';
  if (days == 1) return '어제';
  if (days < 7) return '$days일 전';
  return '${local.month}월 ${local.day}일';
}

/// 근무일 → '11월 7일(토)' · '11월 7일(토) ~ 8일(일)' · '11월 30일(일) ~ 12월 2일(화)'.
/// 날짜가 없으면 요일('주말'), 그것도 없으면 null. DATE는 KST 자정을 UTC로 들고 있어 toLocal로 되돌린다.
String? formatWorkDays(DateTime? start, DateTime? end, String? weekdays) {
  const wd = ['월', '화', '수', '목', '금', '토', '일'];
  String md(DateTime d, {bool month = true}) =>
      '${month ? '${d.month}월 ' : ''}${d.day}일(${wd[d.weekday - 1]})';
  if (start == null) return formatWeekdays(weekdays);
  final s = start.toLocal();
  final e = (end ?? start).toLocal();
  if (s.year == e.year && s.month == e.month && s.day == e.day) return md(s);
  return '${md(s)} ~ ${md(e, month: e.month != s.month)}';
}

/// 공고 기간(start~end)에 [day]가 들어가나. 근무일이 없는 공고(장기·협의)는 아니다
bool worksOn(DateTime? start, DateTime? end, DateTime day) {
  if (start == null) return false;
  DateTime d(DateTime x) {
    final l = x.toLocal();
    return DateTime(l.year, l.month, l.day);
  }

  return !day.isBefore(d(start)) && !day.isAfter(d(end ?? start));
}

/// 공고 달력에서 [tap]을 눌렀을 때의 새 (시작, 끝). 하루를 고른 뒤 다른 날을 누르면 그 사이 며칠,
/// 이미 며칠이거나 14일을 넘으면 누른 날부터 다시, 고른 하루를 또 누르면 지운다.
(DateTime?, DateTime?) nextWorkRange(DateTime? start, DateTime? end, DateTime tap) {
  DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
  final t = day(tap);
  if (start == null) return (t, t);
  final s = day(start), e = day(end ?? start);
  if (s != e) return (t, t);
  if (t == s) return (null, null);
  final (a, b) = t.isBefore(s) ? (t, s) : (s, t);
  return b.difference(a).inDays < 14 ? (a, b) : (t, t);
}

/// 급여 단위 오입력 의심 — 서버 utils/jobPay.js PAY_UNIT_LIMITS와 같은 기준(바꾸면 둘 다).
/// 끝(등록 방식 선택 뒤)에서야 서버가 되묻던 걸 급여 입력 자리에서 먼저 묻는다.
/// 60일간 되물음 10건 중 5건이 거기서 등록을 포기했다(2026-10-29).
String? payUnitSuspect(String? payType, int pay) {
  const limits = {
    '시급': (max: 100000, min: 0, hint: '일급'),
    '일급': (max: 1000000, min: 0, hint: '월급'),
    '주급': (max: 3000000, min: 0, hint: '월급'),
    '월급': (max: 20000000, min: 500000, hint: '시급이나 일급'),
  };
  final l = limits[(payType ?? '').trim()];
  if (l == null || pay <= 0) return null;
  if (pay > l.max || pay < l.min) {
    return '$payType ${NumberFormat('#,###').format(pay)}원이 맞나요? ${l.hint} 금액은 아닌지 확인해 주세요.';
  }
  return null;
}
