import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../config/constants.dart';
import 'authenticated_http_client.dart';

/// 아리 첫 묶음(#419) — 서버 /api/ari. 계약: backend docs/superpowers/plans/2026-12-04-ari-bundle1-api.md
/// 절대시각(*_at)은 ISO UTC로 오고 화면엔 KST. 근무일·시간 문자열은 그대로. 보낼 때는 KST 'YYYY-MM-DD HH:mm'.
class AriService {
  static Future<Map<String, dynamic>> _call(String method, String path, [Map<String, dynamic>? body]) async {
    final uri = Uri.parse('$baseUrl/api/ari$path');
    final r =
        method == 'GET'
            ? await AuthenticatedHttpClient.get(uri)
            : await AuthenticatedHttpClient.postJson(uri, body: body);
    Map<String, dynamic> m;
    try {
      m = (jsonDecode(r.body) as Map).cast<String, dynamic>();
    } catch (_) {
      m = const {};
    }
    if (r.statusCode >= 300) {
      final code = m['code']?.toString();
      throw AriException(_friendly[code] ?? m['message']?.toString() ?? '잠시 후 다시 해 주세요.', code);
    }
    return m;
  }

  static List<Map<String, dynamic>> _list(Object? v) =>
      ((v as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

  // ── 사장님 ──
  static Future<Map<String, dynamic>> today() => _call('GET', '/today');
  static Future<List<Map<String, dynamic>>> staff() async => _list((await _call('GET', '/staff'))['staff']);
  static Future<Map<String, dynamic>> addStaff(String name, String phone) =>
      _call('POST', '/staff', {'name': name, 'phone': phone});
  static Future<List<Map<String, dynamic>>> slots() async => _list((await _call('GET', '/slots'))['slots']);
  static Future<Map<String, dynamic>> createSlot({
    required String workDate,
    required String start,
    required String end,
    int? staffId,
  }) => _call('POST', '/slots', {
    'work_date': workDate,
    'start_time': start,
    'end_time': end,
    if (staffId != null) 'staff_id': staffId,
  });
  static Future<Map<String, dynamic>> assign(int slotId, int staffId) =>
      _call('POST', '/slots/$slotId/assign', {'staff_id': staffId});
  static Future<Map<String, dynamic>> qr() => _call('GET', '/qr');
  static Future<List<Map<String, dynamic>>> candidates(int id) async =>
      _list((await _call('GET', '/assignments/$id/candidates'))['candidates']);
  static Future<List<Map<String, dynamic>>> replace(int id, List<int> staffIds, List<int> workerIds) async => _list(
    (await _call('POST', '/assignments/$id/replace', {'staff_ids': staffIds, 'worker_ids': workerIds}))['offers'],
  );

  // ── 공통 ──
  static Future<Map<String, dynamic>> detail(int id) => _call('GET', '/assignments/$id');

  /// 공고 근무(confirmation_id)의 채팅방 — 서버가 chat_room_id를 주면 그것, 아니면 알바생 본인으로 공고 방을 찾는다
  static Future<int?> workChatRoom(Map a, {int? workerId}) async {
    final direct = int.tryParse('${a['chat_room_id'] ?? ''}');
    final jobId = (a['slot'] as Map?)?['job_id'];
    if (direct != null || jobId == null || workerId == null) return direct;
    final r = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/chat/get-room?jobId=$jobId&workerId=$workerId'));
    if (r.statusCode != 200) return null;
    return int.tryParse('${(jsonDecode(r.body) as Map)['chatRoomId'] ?? ''}');
  }
  static Future<List<Map<String, dynamic>>> me() async => _list((await _call('GET', '/me'))['assignments']);

  /// [reason]은 선택. 지금 서버는 저장하지 않고 받기만 한다
  static Future<Map<String, dynamic>> answer(int id, bool yes, {String? reason}) => _call(
    'POST',
    '/assignments/$id/answer',
    {'answer': yes ? 'yes' : 'no', if (reason != null && reason.isNotEmpty) 'reason': reason},
  );

  /// 출근·퇴근. request_id는 누를 때마다 새로, 통신 오류로 다시 보낼 때는 같은 값(서버가 한 번만 남긴다).
  /// REQUEST_ID_REUSED(다른 근무에 쓴 값과 겹침)면 새 값으로 한 번 더.
  static Future<Map<String, dynamic>> punch(int id, String kind, {String? method, String? qr, String? at}) async {
    Map<String, dynamic> body() => {
      'kind': kind,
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

  static Future<Map<String, dynamic>> setBreak(int id, String answer, [int? minutes]) =>
      _call('POST', '/assignments/$id/break', {'answer': answer, if (minutes != null) 'minutes': minutes});
  static Future<Map<String, dynamic>> confirm(int id, int version) =>
      _call('POST', '/assignments/$id/confirm', {'version': version});
  static Future<Map<String, dynamic>> correct(int id, Map<String, dynamic> body) =>
      _call('POST', '/assignments/$id/corrections', body);
  static Future<Map<String, dynamic>> answerCorrection(int correctionId, bool agree) =>
      _call('POST', '/corrections/$correctionId/answer', {'answer': agree ? 'agree' : 'disagree'});
}

/// 서버 오류 코드 → 쉬운 안내(나머지는 서버 message 그대로)
const _friendly = {
  'BAD_RANGE': '출근이 퇴근보다 늦거나 같아서 남기지 않았어요. 시간이 다르면 [고치기]로 바로잡아 주세요.',
  'FUTURE_AT': '아직 오지 않은 시각은 적을 수 없어요. 지금보다 이른 시각으로 골라 주세요.',
  'STALE_CORRECTION': '그사이 새 기록이 들어와 이 고친 값은 쓸 수 없게 됐어요. 다시 고쳐 주세요.',
  'ACCEPTED_LOCKED': '대신 가기로 한 뒤에는 앱에서 못 가요로 바꿀 수 없어요. 사장님께 직접 알려 주세요.',
  // 묶음 2a: 공고로 채용된 근무는 수락·취소·대타가 채팅의 근무 약속이 원본
  'USE_WORK_CONFIRMATION': '공고로 잡힌 근무예요. 갈게요·못 가요·대타는 채팅의 근무 약속에서 해 주세요.',
};

class AriException implements Exception {
  final String message;
  final String? code;
  AriException(this.message, [this.code]);
  @override
  String toString() => message;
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

String ariYmd(DateTime kst) => '${kst.year}-${_two(kst.month)}-${_two(kst.day)}';
String ariTodayYmd([DateTime? nowUtc]) => ariYmd((nowUtc ?? DateTime.now()).toUtc().add(_kst));

/// '12월 5일(금)'
String ariDay(String ymd) {
  final d = DateTime.tryParse(ymd);
  return d == null ? ymd : '${d.month}월 ${d.day}일(${'월화수목금토일'[d.weekday - 1]})';
}

String ariWhen(Map slot) => '${ariDay('${slot['work_date']}')} ${slot['start_time']}~${slot['end_time']}';

/// 'HH:mm' → 보낼 KST 'YYYY-MM-DD HH:mm'. 근무 시간대(시작~끝, 끝이 이르면 다음 날)에 가장 가까운 날짜로 본다
/// — 서버 링크 규칙과 같다. 22:00~02:00 근무의 '01:00'은 다음 날, 09:00~15:00의 '15:05'는 그날.
String ariAt(Map slot, String hm) {
  final wd = DateTime.parse('${slot['work_date']}');
  DateTime at(DateTime d, String t) =>
      DateTime(d.year, d.month, d.day, int.parse(t.substring(0, 2)), int.parse(t.substring(3, 5)));
  final start = at(wd, '${slot['start_time']}');
  var end = at(wd, '${slot['end_time']}');
  if (!end.isAfter(start)) end = end.add(const Duration(days: 1));
  int gap(DateTime c) =>
      c.isBefore(start)
          ? start.difference(c).inMinutes
          : c.isAfter(end)
          ? c.difference(end).inMinutes
          : 0;
  final best = [-1, 0, 1].map((n) => at(wd.add(Duration(days: n)), hm)).reduce((a, b) => gap(b) < gap(a) ? b : a);
  return '${ariYmd(best)} $hm';
}

String ariMinutes(int m) {
  final h = m ~/ 60, r = m % 60;
  return h == 0
      ? '$r분'
      : r == 0
      ? '$h시간'
      : '$h시간 $r분';
}

String ariBreak(Object? min) =>
    min == null
        ? '미응답'
        : min == 0
        ? '못 쉬었어요'
        : ariMinutes((min as num).toInt());

const ariAnswerLabel = {'pending': '미응답', 'yes': '갈게요', 'no': '못 가요'};
const ariStateLabel = {
  'before': '예정',
  'working': '출근',
  'needs_check': '확인 필요',
  'waiting': '확인 대기',
  'disputed': '확인 중',
  'confirmed': '양쪽 확인',
  // 배정 state(12-05): 기록 상태보다 먼저 보여 준다
  'cant_come': '못 와요',
  'finding': '대타 찾는 중',
  'closed': '닫힘',
};
const ariMethodLabel = {'qr': 'QR 확인', 'owner': '사장님 대신 적기', 'link': '링크', 'app': '앱(확인 없음)'};

/// 사장님 QR에 그리는 값. 알바생이 휴대폰 카메라로 찍으면 albailju://ari/punch 로 앱이 열린다(스캐너 패키지 없이).
String ariQrData(String code) => 'albailju://ari/punch?qr=${Uri.encodeQueryComponent(code)}';

// ── 알바생 근무 한 건에서 지금 보여 줄 단계 ──
enum AriStep { closed, declined, answer, cancel, punchIn, punchOut, askStart, askBreak, review }

/// 출근을 놓쳐도 [퇴근]은 늘 보인다 → 퇴근 뒤 "몇 시부터"(출근 기록이 비었을 때) → 쉰 시간(미응답이면) → 확인·고치기.
/// 찍기 버튼은 시작 3시간 전부터(서버 TOO_EARLY와 같음).
List<AriStep> ariWorkerSteps(Map a, List punches, {DateTime? nowUtc}) {
  if (a['status'] != 'active') return const [AriStep.closed];
  if (a['answer'] == 'no') return const [AriStep.declined];
  final mine = punches.whereType<Map>().where((p) => p['side'] == 'worker');
  final myIn = mine.any((p) => p['kind'] == 'in');
  final myOut = mine.any((p) => p['kind'] == 'out');
  final r = (a['record'] as Map?) ?? const {};
  final slot = (a['slot'] as Map?) ?? const {};
  final steps = <AriStep>[];
  final start = DateTime.parse('${slot['work_date']}T${slot['start_time']}:00Z').subtract(_kst);
  final now = nowUtc ?? DateTime.now().toUtc();
  if (a['answer'] == 'pending' && !myIn && !myOut) steps.add(AriStep.answer);
  // 원래 직원은 '갈게요' 뒤에도 시작 전이면 [못 가게 됐어요]. 대타로 수락한 사람은 못 바꾼다(ACCEPTED_LOCKED)
  if (a['answer'] == 'yes' && a['replaces_id'] == null && !myIn && !myOut && now.isBefore(start)) {
    steps.add(AriStep.cancel);
  }
  if (!myOut) {
    if (now.isAfter(start.subtract(const Duration(hours: 3)))) {
      if (!myIn) steps.add(AriStep.punchIn);
      steps.add(AriStep.punchOut);
    }
    return steps;
  }
  if (!myIn && r['in_at'] == null) steps.add(AriStep.askStart);
  if (r['break_min'] == null) steps.add(AriStep.askBreak);
  steps.add(AriStep.review);
  return steps;
}
