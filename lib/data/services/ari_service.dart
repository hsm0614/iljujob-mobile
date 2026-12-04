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
      throw AriException(m['message']?.toString() ?? '잠시 후 다시 해 주세요.', m['code']?.toString());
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
  static Future<List<Map<String, dynamic>>> me() async => _list((await _call('GET', '/me'))['assignments']);
  static Future<Map<String, dynamic>> answer(int id, bool yes) =>
      _call('POST', '/assignments/$id/answer', {'answer': yes ? 'yes' : 'no'});

  /// 출근·퇴근. request_id는 누를 때마다 새로, 통신 오류로 다시 보낼 때는 같은 값(서버가 한 번만 남긴다).
  static Future<Map<String, dynamic>> punch(int id, String kind, {String? method, String? qr, String? at}) async {
    final body = {
      'kind': kind,
      'request_id': const Uuid().v4(),
      if (method != null) 'method': method,
      if (qr != null) 'qr': qr,
      if (at != null) 'at': at,
    };
    try {
      return await _call('POST', '/assignments/$id/punch', body);
    } on AriException {
      rethrow;
    } catch (_) {
      return _call('POST', '/assignments/$id/punch', body); // 같은 request_id로 한 번 더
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

/// 근무일 + 'HH:mm' → 보낼 KST 'YYYY-MM-DD HH:mm'. [notBefore]('HH:mm')보다 이르거나 같으면 다음 날(자정 넘김 퇴근)
String ariAt(String workDate, String hm, {String? notBefore}) {
  var d = DateTime.parse(workDate);
  if (notBefore != null && hm.compareTo(notBefore) <= 0) d = d.add(const Duration(days: 1));
  return '${ariYmd(d)} $hm';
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
};
const ariMethodLabel = {'qr': 'QR 확인', 'owner': '사장님 대신 적기', 'link': '링크', 'app': '앱(확인 없음)'};

/// 사장님 QR에 그리는 값. 알바생이 휴대폰 카메라로 찍으면 albailju://ari/punch 로 앱이 열린다(스캐너 패키지 없이).
String ariQrData(String code) => 'albailju://ari/punch?qr=${Uri.encodeQueryComponent(code)}';

// ── 알바생 근무 한 건에서 지금 보여 줄 단계 ──
enum AriStep { closed, declined, answer, punchIn, punchOut, askStart, askBreak, review }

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
  if (a['answer'] == 'pending' && !myIn && !myOut) steps.add(AriStep.answer);
  if (!myOut) {
    final start = DateTime.parse('${slot['work_date']}T${slot['start_time']}:00Z').subtract(_kst);
    if ((nowUtc ?? DateTime.now().toUtc()).isAfter(start.subtract(const Duration(hours: 3)))) {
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
