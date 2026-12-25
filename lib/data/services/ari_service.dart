import 'dart:convert';
import 'package:flutter/foundation.dart' show ValueNotifier;

import 'package:uuid/uuid.dart';

import '../../config/constants.dart';
import '../../utils/chat_stage.dart' show inShiftWindow;
import 'authenticated_http_client.dart';
import 'install_tracker.dart';

/// 아리 첫 묶음(#419) — 서버 /api/ari. 계약: backend docs/superpowers/plans/2026-12-04-ari-bundle1-api.md
/// 절대시각(*_at)은 ISO UTC로 오고 화면엔 KST. 근무일·시간 문자열은 그대로. 보낼 때는 KST 'YYYY-MM-DD HH:mm'.
class AriService {
  static Future<Map<String, dynamic>> _call(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final uri = Uri.parse('$baseUrl/api/ari$path');
    final r = method == 'GET'
        ? await AuthenticatedHttpClient.get(uri)
        : method == 'DELETE'
        ? await AuthenticatedHttpClient.delete(uri)
        : await AuthenticatedHttpClient.postJson(uri, body: body);
    Map<String, dynamic> m;
    try {
      m = (jsonDecode(r.body) as Map).cast<String, dynamic>();
    } catch (_) {
      m = const {};
    }
    if (r.statusCode >= 300) {
      final code = m['code']?.toString();
      if (code == 'WORK_TAB_PAID') throw WorkTabPaid(m);
      throw AriException(
        _friendly[code] ?? m['message']?.toString() ?? '잠시 후 다시 해 주세요.',
        code,
      );
    }
    return m;
  }

  static List<Map<String, dynamic>> _list(Object? v) =>
      ((v as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();

  // ── 사장님 ──
  static Future<Map<String, dynamic>> today() => _call('GET', '/today');

  /// 아리에게 맡기기(12-08) — {available, evening, missing}, 단계 off·ask·auto
  static Future<Map<String, dynamic>> agent() => _call('GET', '/agent');
  static Future<Map<String, dynamic>> setAgent(String job, String level) =>
      _call('POST', '/agent', {'job': job, 'level': level});
  /// 빠진 퇴근을 알바생에게 아리가 묻기(사장님이 누름)
  static Future<Map<String, dynamic>> askMissing(int id) =>
      _call('POST', '/assignments/$id/ask-missing');

  /// 사장님 하단 두 번째 칸을 '출퇴근'으로 쓰는지(시범 가게). 켜지면 공고 지도는 홈 위 버튼으로 간다
  static final attendanceTab = ValueNotifier<bool>(false);
  static Future<void> checkAttendanceTab() async {
    try {
      attendanceTab.value = (await attendance('today'))['enabled'] == true;
    } catch (_) {}
  }

  static Future<Map<String, dynamic>> attendance(
    String range, {
    String? date,
  }) => _call(
    'GET',
    '/attendance?range=${Uri.encodeQueryComponent(range)}${date == null ? '' : '&date=${Uri.encodeQueryComponent(date)}'}',
  );

  static Future<void> scheduleOff(int id, String date) async {
    await _call('POST', '/schedules/$id/off', {'date': date});
  }

  static Future<Map<String, dynamic>> requestQuit(
    int id,
    String lastDate,
    String? reason,
  ) => _call('POST', '/schedules/$id/quit', {
    'last_date': lastDate,
    if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
  });
  static Future<Map<String, dynamic>> cancelQuit(int id) =>
      _call('DELETE', '/schedules/$id/quit');
  static Future<Map<String, dynamic>> answerQuit(int id, String answer) =>
      _call('POST', '/schedules/$id/quit/answer', {'answer': answer});

  static Future<void> endSchedule(
    int id,
    String lastDate, {
    String? reason,
  }) async {
    await _call('POST', '/schedules/$id/end', {
      'last_date': lastDate,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });
  }

  static Future<List<Map<String, dynamic>>> staff() async =>
      _list((await _call('GET', '/staff'))['staff']);
  static Future<Map<String, dynamic>> addStaff(String name, String phone) =>
      _call('POST', '/staff', {'name': name, 'phone': phone});
  static Future<List<Map<String, dynamic>>> slots() async =>
      _list((await _call('GET', '/slots'))['slots']);
  static Future<Map<String, dynamic>> createSlot({
    required String workDate,
    required String start,
    required String end,
    int? staffId,
    int? hourlyWage,
  }) => _call('POST', '/slots', {
    'work_date': workDate,
    'start_time': start,
    'end_time': end,
    if (staffId != null) 'staff_id': staffId,
    if (hourlyWage != null) 'hourly_wage': hourlyWage,
  });
  static Future<Map<String, dynamic>> assign(int slotId, int staffId) =>
      _call('POST', '/slots/$slotId/assign', {'staff_id': staffId});
  static Future<Map<String, dynamic>> qr() => _call('GET', '/qr');
  static Future<List<Map<String, dynamic>>> candidates(int id) async =>
      _list((await _call('GET', '/assignments/$id/candidates'))['candidates']);
  static Future<List<Map<String, dynamic>>> replace(
    int id,
    List<int> staffIds,
    List<int> workerIds,
  ) async => _list(
    (await _call('POST', '/assignments/$id/replace', {
      'staff_ids': staffIds,
      'worker_ids': workerIds,
    }))['offers'],
  );

  // ── 공통 ──
  static Future<Map<String, dynamic>> detail(int id) =>
      _call('GET', '/assignments/$id');

  /// 공고 근무(confirmation_id)의 채팅방 — 서버가 chat_room_id를 주면 그것, 아니면 알바생 본인으로 공고 방을 찾는다
  static Future<int?> workChatRoom(Map a, {int? workerId}) async {
    final direct = int.tryParse('${a['chat_room_id'] ?? ''}');
    // 근무표로만 만난 사이도 채팅으로 — 서버가 근무 약속 방 → 예전 방 → 새 근무 채팅방 순으로 준다(12-08 대표)
    if (direct == null && a['id'] != null) {
      try {
        final r = await _call('POST', '/assignments/${a['id']}/chat');
        final id = int.tryParse('${r['chatRoomId'] ?? ''}');
        if (id != null) return id;
      } catch (_) {} // 옛 서버·앱 없는 알바생 → 아래 옛 길
    }
    final jobId = (a['slot'] as Map?)?['job_id'];
    if (direct != null || jobId == null || workerId == null) return direct;
    final r = await AuthenticatedHttpClient.get(
      Uri.parse('$baseUrl/api/chat/get-room?jobId=$jobId&workerId=$workerId'),
    );
    if (r.statusCode != 200) return null;
    return int.tryParse('${(jsonDecode(r.body) as Map)['chatRoomId'] ?? ''}');
  }

  /// 채팅방 머리(상대 이름·가게 이름)용 jobInfo — 푸시로 여는 길과 같은 /api/chat/detail. 실패하면 빈 맵
  static Future<Map<String, dynamic>> chatJobInfo(int roomId) async {
    try {
      final r = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/chat/detail/$roomId'),
      );
      if (r.statusCode != 200) return {};
      final body = jsonDecode(utf8.decode(r.bodyBytes));
      return body is Map
          ? Map<String, dynamic>.from((body['jobInfo'] ?? body) as Map)
          : {};
    } catch (_) {
      return {};
    }
  }

  static Future<List<Map<String, dynamic>>> me() async =>
      _list((await _call('GET', '/me'))['assignments']);

  static String meRangePath(DateTime month) =>
      '/me?from=${ariYmd(DateTime(month.year, month.month))}&to=${ariYmd(DateTime(month.year, month.month + 1, 0))}';

  static Future<Map<String, dynamic>> meSummary({DateTime? month}) =>
      _call('GET', month == null ? '/me' : meRangePath(month));

  /// [reason]은 선택. 지금 서버는 저장하지 않고 받기만 한다
  static Future<Map<String, dynamic>> answer(
    int id,
    bool yes, {
    String? reason,
  }) => _call('POST', '/assignments/$id/answer', {
    'answer': yes ? 'yes' : 'no',
    if (reason != null && reason.isNotEmpty) 'reason': reason,
  });

  /// 출근·퇴근. request_id는 누를 때마다 새로, 통신 오류로 다시 보낼 때는 같은 값(서버가 한 번만 남긴다).
  /// REQUEST_ID_REUSED(다른 근무에 쓴 값과 겹침)면 새 값으로 한 번 더.
  static Future<Map<String, dynamic>> punch(
    int id,
    String kind, {
    String? method,
    String? qr,
    String? at,
  }) async {
    final installId = await InstallTracker.existingId();
    Map<String, dynamic> body() => {
      'kind': kind,
      if (installId != null) 'install_id': installId,
      'request_id': const Uuid().v4(),
      if (method != null) 'method': method,
      if (qr != null) 'qr': qr,
      if (at != null) 'at': at,
    };
    final b = body();
    try {
      return await _call('POST', '/assignments/$id/punch', b);
    } on AriException catch (e) {
      if (e.code != 'REQUEST_ID_REUSED') rethrow;
      return _call('POST', '/assignments/$id/punch', body());
    } catch (_) {
      return _call('POST', '/assignments/$id/punch', b); // 같은 request_id로 한 번 더
    }
  }

  static Future<Map<String, dynamic>> setBreak(
    int id,
    String answer, [
    int? minutes,
  ]) => _call('POST', '/assignments/$id/break', {
    'answer': answer,
    if (minutes != null) 'minutes': minutes,
  });

  /// [기록이 맞아요]. 화면을 연 뒤 판 번호만 바뀌고 출근·퇴근·쉰 시간은 그대로면(예: 알림 표시) 한 번 다시 보낸다.
  /// 시간이 바뀌었으면 다시 보내지 않는다 — 사장님이 못 본 기록을 승인하면 안 된다(12-06 점검). 화면이 새로 받아 다시 묻는다
  static Future<Map<String, dynamic>> confirm(
    int id,
    Map shown, {
    bool? includeOutside,
  }) async {
    try {
      return await _call('POST', '/assignments/$id/confirm', {
        'version': shown['version'],
        if (includeOutside != null) 'include_outside': includeOutside,
      });
    } on AriException catch (e) {
      if (e.code != 'STALE_VERSION') rethrow;
      final fresh = ((await detail(id))['record'] as Map?) ?? const {};
      final same = [
        'in_at',
        'out_at',
        'break_min',
      ].every((k) => '${fresh[k]}' == '${shown[k]}');
      if (!same) rethrow;
      return _call('POST', '/assignments/$id/confirm', {
        'version': fresh['version'],
        if (includeOutside != null) 'include_outside': includeOutside,
      });
    }
  }

  static Future<Map<String, dynamic>> correct(
    int id,
    Map<String, dynamic> body,
  ) => _call('POST', '/assignments/$id/corrections', body);
  static Future<Map<String, dynamic>> answerCorrection(
    int correctionId,
    bool agree,
  ) => _call('POST', '/corrections/$correctionId/answer', {
    'answer': agree ? 'agree' : 'disagree',
  });

  // ── 묶음 2b 비서다운 채용(사장님 쪽은 시범 가게만, 아니면 ARI_OFF). 계약: 2026-12-05-ari-bundle2b-api.md ──
  static Future<Map<String, dynamic>> aiReplyInfo(int jobId) =>
      _call('GET', '/jobs/$jobId/ai-reply');

  /// AI 응대 켜기·끄기 — 지금 공고 API 그대로. 켤 때 묻는 것은 시범 기본값과 같다(날짜·경험)
  static Future<void> setAiReply(int jobId, bool on) async {
    final r = await AuthenticatedHttpClient.patchJson(
      Uri.parse('$baseUrl/api/job/$jobId/ai-reply'),
      body: on
          ? {
              'enabled': true,
              'checks': ['date', 'experience'],
            }
          : {'enabled': false},
    );
    if (r.statusCode < 300) return;
    Map m = const {};
    try {
      m = jsonDecode(r.body) as Map;
    } catch (_) {}
    final code = m['code']?.toString();
    throw AriException(
      _friendly[code] ?? m['message']?.toString() ?? '설정을 바꾸지 못했어요.',
      code,
    );
  }

  /// 지원자 카드 — 지원 순서 그대로(앱에서도 정렬하지 않는다)
  static Future<List<Map<String, dynamic>>> applicantCards(int jobId) async =>
      _list((await _call('GET', '/jobs/$jobId/applicants'))['cards']);
  static Future<Map<String, dynamic>> hold(
    int jobId,
    int workerId,
    bool hold,
  ) => _call('POST', '/jobs/$jobId/applicants/$workerId/hold', {'hold': hold});
  static Future<Map<String, dynamic>> closing(int jobId) =>
      _call('GET', '/jobs/$jobId/closing');

  /// 시트에서 체크한 사람에게만(include). 시트를 연 뒤 새로 온 지원자는 서버가 skipped NOT_IN_LIST 로 돌려준다
  static Future<Map<String, dynamic>> sendClosing(
    int jobId, {
    required List<int> include,
    String? message,
  }) => _call('POST', '/jobs/$jobId/closing', {
    'include': include,
    if (message != null) 'message': message,
  });

  // 알바생: 24시간 무응답 안내의 다른 공고 3개
  static Future<List<Map<String, dynamic>>> alternatives(int jobId) async =>
      _list((await _call('GET', '/alternatives?jobId=$jobId'))['jobs']);
}

/// 서버 오류 코드 → 쉬운 안내(나머지는 서버 message 그대로)
const _friendly = {
  'BAD_RANGE': '출근이 퇴근보다 늦거나 같아서 남기지 않았어요. 시간이 다르면 [고치기]로 바로잡아 주세요.',
  'FUTURE_AT': '아직 오지 않은 시각은 적을 수 없어요. 지금보다 이른 시각으로 골라 주세요.',
  'STALE_CORRECTION': '그사이 새 기록이 들어와 이 고친 값은 쓸 수 없게 됐어요. 다시 고쳐 주세요.',
  'ACCEPTED_LOCKED': '대신 가기로 한 뒤에는 앱에서 못 가요로 바꿀 수 없어요. 사장님께 직접 알려 주세요.',
  // 묶음 2a: 공고로 채용된 근무는 수락·취소·대타가 채팅의 근무 약속이 원본
  'USE_WORK_CONFIRMATION': '공고로 잡힌 근무예요. 갈게요·못 가요·대타는 채팅에서 해 주세요.',
  // 묶음 2b
  'ARI_OFF': '아직 시범 운영 중인 기능이에요.',
  'NOT_HOLDABLE': '이미 마감을 알렸거나 지원을 취소한 분이에요.',
  'NOT_HIRED': '채용이 확정된 뒤에 보낼 수 있어요.',
  'CLOSE_NOTICE_SENT': '이미 마감을 알린 지원자예요.',
  'AI_REPLY_JOB_INCOMPLETE': '공고 정보(급여·근무지·시간·설명 50자)를 더 채워야 켤 수 있어요.',
};

class AriException implements Exception {
  final String message;
  final String? code;
  /// 409 SHIFT_OVERLAP — 겹치는 근무 [{date, site, start, end}] (12-25 #2265)
  final List<Map<String, dynamic>> conflicts;
  AriException(this.message, [this.code, this.conflicts = const []]);
  @override
  String toString() => message;
}

/// 근무 칸 유료 막힘(402 WORK_TAB_PAID, 12-08 근무 칸 가격) — 화면은 showWorkTabPaidSheet로 시트를 띄운다.
/// {reason: staff|multi_site, staff_count, limit, free_days_left, message}
class WorkTabPaid extends AriException {
  final Map data;
  WorkTabPaid(this.data)
    : super(
        data['message']?.toString() ?? '근무 관리 직원 4명부터는 구독에 들어 있어요.',
        'WORK_TAB_PAID',
      );
  bool get multiSite => data['reason'] == 'multi_site';
}

// ── 시간·말 ──
const _kst = Duration(hours: 9);
String _two(int n) => n.toString().padLeft(2, '0');

/// ISO UTC → KST 벽시계 DateTime(시간대 없이 숫자만)
DateTime? ariKst(Object? iso) {
  final d = DateTime.tryParse('${iso ?? ''}');
  return d?.toUtc().add(_kst);
}

String ariHm(Object? iso) {
  final d = ariKst(iso);
  return d == null ? '—' : '${_two(d.hour)}:${_two(d.minute)}';
}

String ariYmd(DateTime kst) =>
    '${kst.year}-${_two(kst.month)}-${_two(kst.day)}';
String ariTodayYmd([DateTime? nowUtc]) =>
    ariYmd((nowUtc ?? DateTime.now()).toUtc().add(_kst));

/// '12월 5일(금)'
String ariDay(String ymd) {
  final d = DateTime.tryParse(ymd);
  return d == null ? ymd : '${d.month}월 ${d.day}일(${'월화수목금토일'[d.weekday - 1]})';
}

String ariWhen(Map slot) =>
    '${ariDay('${slot['work_date']}')} ${slot['start_time']}~${slot['end_time']}';

/// 'HH:mm' → 보낼 KST 'YYYY-MM-DD HH:mm'. 근무 시간대(시작~끝, 끝이 이르면 다음 날)에 가장 가까운 날짜로 본다
/// — 서버 링크 규칙과 같다. 22:00~02:00 근무의 '01:00'은 다음 날, 09:00~15:00의 '15:05'는 그날.
String ariAt(Map slot, String hm) {
  final wd = DateTime.parse('${slot['work_date']}');
  DateTime at(DateTime d, String t) => DateTime(
    d.year,
    d.month,
    d.day,
    int.parse(t.substring(0, 2)),
    int.parse(t.substring(3, 5)),
  );
  final start = at(wd, '${slot['start_time']}');
  var end = at(wd, '${slot['end_time']}');
  if (!end.isAfter(start)) end = end.add(const Duration(days: 1));
  int gap(DateTime c) => c.isBefore(start)
      ? start.difference(c).inMinutes
      : c.isAfter(end)
      ? c.difference(end).inMinutes
      : 0;
  final best = [-1, 0, 1]
      .map((n) => at(wd.add(Duration(days: n)), hm))
      .reduce((a, b) => gap(b) < gap(a) ? b : a);
  return '${ariYmd(best)} $hm';
}

String ariClockOutMessage(Map response) {
  final punch = response['punch'] as Map;
  final at = punch['stated_at'] ?? punch['server_at'];
  final accepted = response['recognized_at'];
  if (accepted != null && ariKst(accepted) != ariKst(at)) {
    return '사장님이 ${ariHm(accepted)} 퇴근으로 적었어요. 다르면 기록이 틀려요를 눌러 주세요.';
  }
  final hm = ariHm(at);
  return response['already'] == true ? '이미 $hm에 퇴근했어요.' : '$hm 퇴근을 남겼어요.';
}

/// 쉰 시간을 물을 근무인가 — 예정 4시간 미만이면 법정 휴게가 없어 묻지 않는다(12-06). 시간을 못 읽으면 묻는다
bool ariNeedsBreak(Map slot) {
  int? m(Object? t) {
    final p = '${t ?? ''}'.split(':');
    final h = int.tryParse(p.first),
        mm = p.length > 1 ? int.tryParse(p[1]) : null;
    return h == null || mm == null ? null : h * 60 + mm;
  }

  final s = m(slot['start_time']), e = m(slot['end_time']);
  if (s == null || e == null) return true;
  return (e > s ? e - s : e - s + 1440) >= 240; // 밤샘(끝 ≤ 시작)은 다음 날 끝
}

String ariMinutes(int m) {
  final h = m ~/ 60, r = m % 60;
  return h == 0
      ? '$r분'
      : r == 0
      ? '$h시간'
      : '$h시간 $r분';
}

/// 급여 시간 'N시간 M분'
String ariWorkTime(Object? min) {
  final m = (min as num?)?.toInt() ?? 0;
  return [
    if (m ~/ 60 > 0) '${m ~/ 60}시간',
    if (m % 60 > 0 || m == 0) '${m % 60}분',
  ].join(' ');
}

String ariBreak(Object? min) => min == null
    ? '아직 답 없음'
    : min == 0
    ? '못 쉬었어요'
    : ariMinutes((min as num).toInt());

const ariAnswerLabel = {'pending': '답 기다리는 중', 'yes': '갈게요', 'no': '못 가요'};

/// 사장님·알바생 같은 꼬리표 '확정 → 출근함 → 끝남'(12-06 대표). 기록 확인은 사장님 [기록이 맞아요] 하나
const ariStateLabel = {
  'before': '확정',
  'working': '출근함',
  'needs_check': '끝남',
  'waiting': '끝남',
  'disputed': '확인 중',
  'confirmed': '끝남',
  // 배정 state(12-05): 기록 상태보다 먼저 보여 준다
  'cant_come': '못 와요',
  'finding': '대타 찾는 중',
  'closed': '닫힘',
};

/// 사장님 QR에 그리는 값. 알바생이 휴대폰 카메라로 찍으면 albailju://ari/punch 로 앱이 열린다(스캐너 패키지 없이).
String ariQrData(String code) =>
    'albailju://ari/punch?qr=${Uri.encodeQueryComponent(code)}';

// ── 알바생 근무 한 건에서 지금 보여 줄 단계 ──
enum AriStep {
  closed,
  declined,
  answer,
  cancel,
  punchIn,
  punchOut,
  askStart,
  askBreak,
  review,
}

/// 출근을 놓쳐도 [퇴근]은 늘 보인다 → 퇴근 뒤 "몇 시부터"(출근 기록이 비었을 때) → 쉰 시간(미응답이면) → 확인·고치기.
/// 실시간 출근은 시작 2시간 전부터 종료 전까지, 퇴근은 시작부터.
List<AriStep> ariWorkerSteps(Map a, List punches, {DateTime? nowUtc}) {
  if (a['status'] != 'active') return const [AriStep.closed];
  if (a['answer'] == 'no') return const [AriStep.declined];
  if (a['open_correction']?['by_side'] == 'owner')
    return const [AriStep.review];
  final r = (a['record'] as Map?) ?? const {};
  final mine = punches.whereType<Map>().where((p) => p['side'] == 'worker');
  // 사장님이 대신 적은 출근·퇴근도 찍힌 것으로 본다 — 아니면 출근한 뒤에도 [출근했어요]가 남았다(12-09)
  final myIn = r['in_at'] != null || mine.any((p) => p['kind'] == 'in');
  final myOut = r['out_at'] != null || mine.any((p) => p['kind'] == 'out');
  final slot = (a['slot'] as Map?) ?? const {};
  final steps = <AriStep>[];
  final start = DateTime.parse(
    '${slot['work_date']}T${slot['start_time']}:00Z',
  ).subtract(_kst);
  final now = nowUtc ?? DateTime.now().toUtc();
  if (a['answer'] == 'pending' && !myIn && !myOut) steps.add(AriStep.answer);
  // 원래 직원은 '갈게요' 뒤에도 시작 전이면 [못 가게 됐어요]. 대타로 수락한 사람은 못 바꾼다(ACCEPTED_LOCKED)
  if (a['answer'] == 'yes' &&
      a['replaces_id'] == null &&
      !myIn &&
      !myOut &&
      now.isBefore(start)) {
    steps.add(AriStep.cancel);
  }
  if (!myOut) {
    if (!myIn &&
        inShiftWindow(
          slot['work_date'],
          startTime: slot['start_time'],
          endTime: slot['end_time'],
          now: now,
        )) {
      steps.add(AriStep.punchIn);
    }
    if (!now.isBefore(start)) steps.add(AriStep.punchOut);
    return steps;
  }
  if (!myIn && r['in_at'] == null) steps.add(AriStep.askStart);
  if (r['break_min'] == null && ariNeedsBreak(slot))
    steps.add(AriStep.askBreak);
  steps.add(AriStep.review);
  return steps;
}

// ── 지원자 카드 사실 칸(묶음 2b) ──
/// 카드에 늘 보이는 사실 칸 순서. 빈 칸은 '자료 부족'. 사장님 질문은 답이 있을 때만
const ariFactKeys = ['available', 'experience', 'distance_km', 'attendance'];
const _factLabel = {
  'available': '가능 날짜',
  'experience': '경험',
  'period': '일할 기간',
  'health_cert': '보건증',
  'owner_question': '사장님 질문',
  'distance_km': '거리',
  'attendance': '지난 출근',
  'cancels': '지원 취소',
};

/// (이름, 값, 확인 시점, 가림). 값이 null 이면 자료 부족. masked = 서버가 나이·성별·외모 표현을 '(가림)'으로 바꾼 칸
typedef AriFact = ({String label, String? value, String asOf, bool masked});

String _factValue(String key, Map f) {
  if (key == 'distance_km') {
    final v = (f['value'] as num?)?.toDouble();
    return v == null ? '' : '${v < 10 ? v.toStringAsFixed(1) : v.round()}km';
  }
  if (key == 'cancels') return '최근 7일 ${f['value']}번 취소했어요';
  if (key == 'attendance') {
    final total = (f['total'] as num?)?.toInt() ?? 0;
    return total == 0
        ? ''
        : '$total번 중 ${(f['attended'] as num?)?.toInt() ?? 0}번 왔어요';
  }
  return '${f['value'] ?? ''}'.trim();
}

/// 확인 시점: 날짜만 오면 'M/d 근무 기준', 시각이면 KST 'M/d HH:mm 확인', 없으면 '확인 시점 모름'
String ariAsOf(Object? raw) {
  final s = '${raw ?? ''}'.trim();
  if (s.isEmpty) return '확인 시점 모름';
  if (s.length == 10) {
    final d = DateTime.tryParse(s);
    return d == null ? '확인 시점 모름' : '${d.month}/${d.day} 근무 기준';
  }
  final k = ariKst(s);
  return k == null
      ? '확인 시점 모름'
      : '${k.month}/${k.day} ${_two(k.hour)}:${_two(k.minute)} 확인';
}

List<AriFact> ariFacts(Map facts) {
  final keys = [...ariFactKeys];
  // 일할 기간·보건증은 값이 있을 때만(대부분 비어 있어 '자료 부족'이 늘면 소음)
  for (final k in ['health_cert', 'period']) {
    if (facts[k] != null) keys.insert(2, k);
  }
  if (facts['owner_question'] != null) keys.insert(2, 'owner_question');
  if (facts['cancels'] != null) keys.insert(0, 'cancels'); // 반복 취소는 목록 카드(두 칸만 보임)에서도 보이게 맨 앞
  final out = <AriFact>[];
  for (final k in keys) {
    final f = facts[k];
    final v = f is Map ? _factValue(k, f) : '';
    out.add((
      label: _factLabel[k]!,
      value: v.isEmpty ? null : v,
      asOf: f is Map && v.isNotEmpty ? ariAsOf(f['as_of']) : '',
      masked: f is Map && f['masked'] == true,
    ));
  }
  return out;
}

const ariCardStatusLabel = {
  'held': '대기로 둠',
  'proposed': '답 기다리는 중',
  'hired': '확정',
  'completed': '끝남',
  'closed': '마감 알림 보냄',
};
const ariAiStatusLabel = {'asking': '아리가 묻는 중', 'complete': '아리 확인 끝'};
