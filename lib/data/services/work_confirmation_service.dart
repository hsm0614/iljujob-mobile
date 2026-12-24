import 'dart:convert';
import 'package:iljujob/config/constants.dart';
import 'package:iljujob/utils/chat_stage.dart';
import 'authenticated_http_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class CheckinRequest {
  final int id;
  final String state, reason;
  final String? rejectReason;
  final DateTime requestedAt;

  CheckinRequest.fromJson(Map<String, dynamic> data)
    : id = data['id'] as int,
      state = data['state'] as String,
      reason = data['reason'] as String,
      rejectReason = data['reject_reason'] as String?,
      requestedAt = WorkConfirmation._parseUtc(data['requested_at'])!.toUtc();

  String get time {
    final kst = requestedAt.add(const Duration(hours: 9));
    return '${kst.hour.toString().padLeft(2, '0')}:${kst.minute.toString().padLeft(2, '0')}';
  }

  String get workerLine => state == 'pending'
      ? '$time에 출근 요청했어요 · 사장님 확인을 기다려요'
      : '출근 요청이 거절됐어요: ${rejectReason ?? ''}';
}

class WorkConfirmation {
  final CheckinRequest? checkinRequest;
  final int id;
  final int chatRoomId;
  final int jobId;
  final int workerId;
  final int clientId;
  final String workDate;
  final String startTime;
  final String endTime;
  final int hourlyWage; // 이름과 달리 단위당 금액 — 단위는 payType
  /// 약속 단위(서버 wc.pay_type, 12-16): 시급·일급·주급·월급. 옛 제안은 null
  final String? payType;
  final String? location;
  final String status;
  final String? workerName;
  final String? companyName;
  /// 근로계약서: null(없음) · client_signed(알바생 서명 전) · signed · void
  final String? contractStatus;
  /// 아리로 보낸 계약서 근무 시간 변경이 알바생 확인을 기다리는 중이면 그 id(12-24 #2122, 서버 contract_change_id)
  final int? contractChangeId;
  final int? jobPay; // 공고 급여 — 알바생 조건 지킴이가 비교
  final String? jobPayType;
  final String? calendarUrl; // 알바생에게만 — .ics(서명된 링크)
  /// 서버가 붙인다(묶음 2a): 근무가 끝난 제안 — 수락 불가, 확정처럼 보이면 안 된다
  final bool expired;
  /// 시범 가게(아리)면 이 약속의 근무 기록 번호 — 출퇴근·정정은 아리 근무 화면에서
  final int? ariAssignmentId;
  /// 아리 기록의 퇴근 시각(서버 ari_out_at). 있으면 알바생 [퇴근했어요]를 다시 띄우지 않는다
  final DateTime? ariOutAt;
  /// 여러 날 제안(묶음 2b)이면 같은 묶음의 첫 약속 번호. 하루짜리는 null
  final int? groupId;
  /// 수락 시각(서버 accepted_at). 없으면 한 번도 수락된 적 없는 제안
  final DateTime? acceptedAt;

  /// 카드가 제안된 시각(UTC). 서버는 proposed_at 을 UTC_TIMESTAMP() 로 쓰고
  /// wc.* 로 그대로 내려준다. 이걸 안 읽으면 카드를 대화 흐름에 끼워넣을
  /// 수 없어 항상 맨 아래로 밀린다.
  final DateTime? proposedAt;

  const WorkConfirmation({
    this.checkinRequest,
    required this.id,
    required this.chatRoomId,
    required this.jobId,
    required this.workerId,
    required this.clientId,
    required this.workDate,
    required this.startTime,
    required this.endTime,
    required this.hourlyWage,
    this.payType,
    this.location,
    required this.status,
    this.workerName,
    this.companyName,
    this.proposedAt,
    this.contractStatus,
    this.contractChangeId,
    this.jobPay,
    this.jobPayType,
    this.calendarUrl,
    this.expired = false,
    this.ariAssignmentId,
    this.ariOutAt,
    this.groupId,
    this.acceptedAt,
  });

  /// 급여 단위. 단위가 없는 옛 제안은 2만 원 이상을 일급으로 본다(옛 카드와 같은 기준)
  String get payUnit => payType ?? (hourlyWage >= 20000 ? '일급' : '시급');

  /// 알바생이 [어려워요]로 거절한 제안 — 수락된 적 없이 취소됐다(확정 뒤 취소와 구분)
  bool get isDeclinedProposal => status == 'cancelled' && acceptedAt == null;

  /// 지난 제안: 서버 expired, 또는 근무일이 지난 제안(서버가 아직 안 붙인 옛 응답)
  bool get isExpiredProposal => isExpiredProposalAt();
  bool isExpiredProposalAt({DateTime? now}) =>
      status == 'proposed' && (expired || isWorkDatePast(workDate, now: now));

  /// 진행 단계 0~4: 제안 보냄 → 수락 대기 → 확정 → 출근 → 완료. 끝난 제안·취소·노쇼는 -1(단계 숨김)
  int get progressStep {
    if (isExpiredProposal) return -1;
    return switch (status) {
      'proposed' => 1,
      'accepted' || 'scheduled' || 'day_before_confirmed' || 'day_of_confirmed' => 2,
      'checked_in' => 3,
      'completed' => 4,
      _ => -1,
    };
  }

  factory WorkConfirmation.fromJson(Map<String, dynamic> j) => WorkConfirmation(
    checkinRequest: j['checkin_request'] == null ? null : CheckinRequest.fromJson(j['checkin_request']),
    id: j['id'] as int,
    chatRoomId: j['chat_room_id'] as int,
    jobId: j['job_id'] as int,
    workerId: j['worker_id'] as int,
    clientId: j['client_id'] as int,
    workDate: j['work_date']?.toString() ?? '',
    startTime: j['start_time']?.toString() ?? '',
    endTime: j['end_time']?.toString() ?? '',
    hourlyWage: (j['hourly_wage'] as num?)?.toInt() ?? 0,
    payType: const ['시급', '일급', '주급', '월급'].contains(j['pay_type']) ? j['pay_type'] as String : null,
    location: j['location']?.toString(),
    status: j['status']?.toString() ?? 'proposed',
    workerName: j['worker_name']?.toString(),
    companyName: j['company_name']?.toString(),
    proposedAt: _parseUtc(j['proposed_at']),
    contractStatus: j['contract_status']?.toString(),
    contractChangeId: int.tryParse('${j['contract_change_id'] ?? ''}'),
    jobPay: int.tryParse(
      '${j['job_pay'] ?? ''}'.replaceAll(RegExp(r'[^0-9]'), ''),
    ),
    jobPayType: j['job_pay_type']?.toString(),
    calendarUrl: j['calendar_url']?.toString(),
    expired: j['expired'] == true || j['expired'] == 1,
    ariAssignmentId: (j['ari_assignment_id'] as num?)?.toInt(),
    ariOutAt: _parseUtc(j['ari_out_at']),
    groupId: (j['group_id'] as num?)?.toInt(),
    acceptedAt: _parseUtc(j['accepted_at']),
  );

  static DateTime? _parseUtc(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    // "2026-09-11 01:23:45"(MySQL) 과 ISO 둘 다 온다. 전자는 UTC 로 읽는다.
    final iso = s.contains('T') ? s : '${s.replaceFirst(' ', 'T')}Z';
    final dt = DateTime.tryParse(iso);
    return dt?.toLocal();
  }
}

class WorkConfirmationService {
  static Future<void> requestCheckin(
    WorkConfirmation work, String reason,
  ) async {
    // 응답 유실·방 재진입에도 같은 본문으로 재전송한다. 거절 뒤에는 새 키다.
    final prefs = await SharedPreferences.getInstance();
    final slot = 'checkin_request.${work.workerId}.${work.id}';
    final previous = work.checkinRequest?.id ?? 0;
    final prefix = '$previous/$reason/';
    final saved = prefs.getString(slot) ?? '';
    final key = saved.startsWith(prefix) ? saved.substring(prefix.length) : const Uuid().v4();
    if (saved != '$prefix$key' && !await prefs.setString(slot, '$prefix$key')) {
      throw WorkConfirmationException('요청을 준비하지 못했어요. 다시 눌러 주세요.');
    }
    await _postCheckinRequest(work.id, key, reason);
  }

  /// '내 활동' 출근 카드에서 — 지난 요청 번호를 몰라 매번 새 키. 열린 요청이 있으면 서버가 그걸 돌려준다
  static Future<void> requestCheckinById(int confirmationId, String reason) =>
      _postCheckinRequest(confirmationId, const Uuid().v4(), reason);

  static Future<void> _postCheckinRequest(int id, String key, String reason) async {
    final resp = await AuthenticatedHttpClient.postJson(
      Uri.parse('$baseUrl/api/work-confirmation/$id/checkin-requests'),
      body: {'request_id': key, 'reason': reason},
    );
    if ((resp.statusCode != 201 && resp.statusCode != 200) || _body(resp.body)['id'] == null) {
      throw _requestError(resp.body);
    }
  }

  static Future<void> decideCheckin(
    int id, int requestId, {
    String? rejectReason,
  }) async {
    final resp = await AuthenticatedHttpClient.postJson(
      Uri.parse(
        '$baseUrl/api/work-confirmation/$id/checkin-requests/$requestId/decision',
      ),
      body: {
        'decision': rejectReason == null ? 'approve' : 'reject', if (rejectReason != null) 'reason': rejectReason,
      },
    );
    if (resp.statusCode != 200) throw _requestError(resp.body);
  }

  static WorkConfirmationException _requestError(String body) => WorkConfirmationException(switch (_body(body)['code']) {
      'NO_WORK_TODAY' => '지금은 출근을 요청할 시간이 아니에요.',
      'SHIFT_CLOSED' => '이 근무는 이미 끝났어요.',
      'ALREADY_CHECKED_IN' => '이미 출근을 확인했어요.',
      'REQUEST_CLOSED' => '이미 처리한 요청이에요.',
      _ => '처리 결과를 확인하지 못했어요. 다시 눌러 주세요.',
    });
  /// 채용 제안(묶음 2a). 빈 칸은 서버가 공고에서 채운다. 같은 방에 진행 중 제안이 있으면(재시도 포함) 그 번호를 돌려준다
  static Future<int> propose({
    int? chatRoomId,
    required int jobId,
    required int workerId,
    String? workDate,
    List<String>? workDates, // 여러 날(2일 이상, 최대 14일) — 계약서는 같이 못 보낸다(CONTRACT_MULTI_DAY)
    String? startTime,
    String? endTime,
    int? hourlyWage,
    String? payType, // 단위를 같이 보낸다 — 서버가 금액 크기로 단위를 짐작하지 않게(12-16)
    String? location,
    bool contract = false,
    Map<String, dynamic>? contractTerms, // 사장님이 미리보기에서 고친 업무 내용·휴게시간
    String? identityImpUid, // 첫 계약만 필요 — 없으면 서버가 지난 본인인증으로 서명(없으면 NEED_IDENTITY)
    Map<String, dynamic>? schedule,
  }) async {
    final multi = workDates != null && workDates.length > 1;
    final withContract = contract && !multi;
    final body = <String, dynamic>{
      'jobId': jobId,
      'workerId': workerId,
      if (chatRoomId != null) 'chatRoomId': chatRoomId,
      if (multi) 'workDates': workDates else if (workDate != null) 'workDate': workDate,
      if (startTime != null) 'startTime': startTime,
      if (endTime != null) 'endTime': endTime,
      if (hourlyWage != null && hourlyWage > 0) 'hourlyWage': hourlyWage,
      if (hourlyWage != null && hourlyWage > 0 && payType != null) 'payType': payType,
      if (location != null && location.isNotEmpty) 'location': location,
      if (withContract) 'contract': true,
      if (withContract) ...?contractTerms,
      if (withContract && identityImpUid != null) 'identityImpUid': identityImpUid,
      if (schedule != null) 'schedule': schedule,
    };
    var resp = await AuthenticatedHttpClient.postJson(
      Uri.parse(
        '$baseUrl/api/${schedule == null ? 'work-confirmation' : 'work-confirmations'}',
      ),
      body: body,
    );
    if (schedule != null && resp.statusCode == 404) {
      resp = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/work-confirmation'), body: body,
      );
    }
    final b = _body(resp.body);
    if (resp.statusCode == 201) return (b['confirmId'] as num).toInt();
    // 같은 날짜 재시도로 받은 409만 성공. 다른 날짜·조건이면 새로 보낸 게 아니다 —
    // 예전엔 이것도 '보냈어요'로 닫혔다(12-16 바텀시트 검사). 여러 날은 날짜 단위라 409면 아무것도 안 만들어졌다
    if (!multi && resp.statusCode == 409 && b['code'] == 'PROPOSAL_EXISTS') {
      if (b['confirmId'] != null && workDate != null && b['workDate'] == workDate) {
        return (b['confirmId'] as num).toInt();
      }
      throw WorkConfirmationException(
        '이미 보낸 근무가 있어요. 채팅 맨 위 근무에서 확인해 주세요.', code: 'PROPOSAL_EXISTS',
      );
    }
    throw WorkConfirmationException.from(b, '보내지 못했어요. 잠시 후 다시 해 주세요.');
  }

  static Map _body(String s) {
    try {
      final v = jsonDecode(s);
      return v is Map ? v : const {};
    } catch (_) {
      return const {};
    }
  }

  static Future<void> updateStatus(
    int confirmId,
    String status, {
    String actorType = 'worker',
    bool signContract = false,
    String? identityImpUid, // 근로계약서 서명 직전 본인인증(다날)
  }) async {
    final resp = await AuthenticatedHttpClient.patchJson(
      Uri.parse('$baseUrl/api/work-confirmation/$confirmId/status'),
      body: {
        'status': status,
        'actorType': actorType,
        if (signContract) 'signContract': true,
        if (identityImpUid != null) 'identityImpUid': identityImpUid,
      },
    );
    if (resp.statusCode != 200) {
      throw WorkConfirmationException.from(
        _body(resp.body), '처리하지 못했어요. 잠시 후 다시 해 주세요.',
      );
    }
  }

  static Future<RoomWork> getByRoom(int chatRoomId) async {
    // 서버 경로는 /api/work-confirmation(단수)뿐 — 복수형을 먼저 불러 매번 404 뒤 다시 불렀다(72시간 382번, 12-15 Codex)
    final resp = await AuthenticatedHttpClient.get(
      Uri.parse('$baseUrl/api/work-confirmation/room/$chatRoomId'),
    );
    if (resp.statusCode == 200) {
      final decoded = jsonDecode(resp.body);
      final map = decoded is Map ? decoded : null;
      final list = decoded is List
          ? decoded
          : (map?['confirmations'] ??
                map?['work_confirmations'] ??
                map?['items'] ??
                map?['works'] ??
                const []);
      final scheduleJson = map?['schedule'] ??
          (list is List
              ? list.whereType<Map>().map((e) => e['schedule']).whereType<Map>().firstOrNull
              : null);
      return RoomWork(
        (list as List)
            .whereType<Map>()
          .map((e) => WorkConfirmation.fromJson(e.cast<String, dynamic>()))
            .toList(),
        scheduleJson is Map
            ? WorkSchedule.fromJson(scheduleJson.cast<String, dynamic>())
            : null,
      );
    }
    throw WorkConfirmationException('근무 정보를 불러오지 못했어요. 다시 열어 주세요.');
  }
}

class RoomWork {
  final List<WorkConfirmation> confirmations;
  final WorkSchedule? schedule;
  const RoomWork(this.confirmations, this.schedule);
}

class WorkSchedule {
  final int id;
  final List<int> weekdays;
  final String startTime, endTime;
  final String? nextDate, endsOn;
  final Map<String, dynamic>? quit;
  const WorkSchedule({
    required this.id,
    required this.weekdays,
    required this.startTime,
    required this.endTime,
    this.nextDate,
    this.endsOn,
    this.quit,
  });

  factory WorkSchedule.fromJson(Map<String, dynamic> j) {
    final raw = j['weekdays'];
    final days = raw is List ? raw : (raw?.toString() ?? '').split(',');
    return WorkSchedule(
      id: (j['id'] as num).toInt(),
      weekdays: days
          .map((e) => int.tryParse('$e') ?? 0)
          .where((e) => e >= 1 && e <= 7)
          .toList(),
      startTime: j['start_time']?.toString() ?? '',
      endTime: j['end_time']?.toString() ?? '',
      nextDate: j['next_date']?.toString(),
      endsOn: j['ends_on']?.toString(),
      quit: j['quit'] is Map ? (j['quit'] as Map).cast<String, dynamic>() : null,
    );
  }
}

/// 서버가 알려준 이유(본인인증 불일치 등) — 화면에 그대로 보여준다
class WorkConfirmationException implements Exception {
  final String message;
  final String? code; // NEED_CONTRACT_PROFILE 등
  WorkConfirmationException(this.message, {this.code});

  /// 서버 응답 → 쉬운 안내(코드가 없으면 서버 문장)
  factory WorkConfirmationException.from(Map b, String fallback) {
    final code = b['code']?.toString() ?? (b['message'] == 'ALREADY_CHECKED_IN' ? 'ALREADY_CHECKED_IN' : null);
    return WorkConfirmationException(
      friendlyWorkError(code, b) ?? b['message']?.toString() ?? fallback, code: code,
    );
  }
  @override
  String toString() => message;
}

const _missingNames = {
  'workDate': '근무 날짜', 'startTime': '시작 시간', 'endTime': '종료 시간', 'hourlyWage': '급여',
};

/// 채용 제안·근무 약속 오류 코드 → 쉬운 말. 모르는 코드는 null(서버 문장을 쓴다)
String? friendlyWorkError(String? code, [Map b = const {}]) => switch (code) {
  'MISSING_FIELDS' =>
    '${((b['missing'] as List?) ?? const []).map((k) => _missingNames[k] ?? k).join('·')}을(를) 채워 주세요. 공고에 없는 칸이에요.',
  'PROPOSAL_EXISTS' when b['workDate'] != null => '${b['workDate']}에 이미 보낸 제안이 있어요. 그 날짜를 빼고 보내 주세요.',
  'PROPOSAL_EXISTS' => '이미 보낸 근무가 있어요. 채팅 맨 위 근무에서 확인해 주세요.',
  'PROPOSAL_EXPIRED' => '근무 시간이 지난 제안이라 수락할 수 없어요.',
  'CLOSE_NOTICE_SENT' => '이미 마감을 알린 지원자예요.',
  'NEED_IDENTITY' => '처음 계약서를 보낼 때는 본인인증이 필요해요.',
  'NEED_PUNCH' => '출근 기록이 없어요. 출퇴근 기록에서 [대신 적기]를 하거나, 오지 않았다면 노쇼로 처리해 주세요.',
  'ALREADY_CHECKED_IN' => '출근 기록이 있어서 노쇼로 처리할 수 없어요. 기록이 틀렸으면 출퇴근 기록에서 고쳐 주세요.',
  'USE_PROPOSAL' => '이 기능은 바뀌었어요. [채용 제안하기]로 보내 주세요.',
  'BAD_WORK_DATES' => '${b['message'] ?? '날짜를 다시 골라 주세요.'}',
  'CONTRACT_MULTI_DAY' => '여러 날 제안에는 계약서를 같이 보낼 수 없어요. 수락 뒤 날짜별로 보내 주세요.',
  _ => null,
};

/// 한 번에 제안할 수 있는 날짜 수(서버 MAX_PROPOSAL_DAYS)
const maxProposalDays = 14;

/// 같은 group_id(여러 날 제안)를 한 묶음으로. 하루짜리는 한 개짜리 묶음. 묶음 안은 날짜순, 묶음 순서는 처음 나온 순서
List<List<WorkConfirmation>> groupWorkConfirmations(
  List<WorkConfirmation> items,
) {
  final out = <List<WorkConfirmation>>[];
  final byGroup = <int, List<WorkConfirmation>>{};
  for (final c in items) {
    final g = c.groupId;
    if (g == null) {
      out.add([c]);
    } else if (byGroup[g] case final list?) {
      list.add(c);
    } else {
      out.add(byGroup[g] = [c]);
    }
  }
  for (final list in byGroup.values) {
    list.sort((a, b) => a.workDate.compareTo(b.workDate));
  }
  return out;
}
