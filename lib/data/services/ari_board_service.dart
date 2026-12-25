import 'dart:convert';
import 'dart:typed_data';

import '../../config/constants.dart';
import 'ari_service.dart';
import 'authenticated_http_client.dart';

typedef BoardJson = Map<String, dynamic>;

List<BoardJson> boardRows(Object? value) =>
    value is List ? value.whereType<BoardJson>().toList() : [];

const boardStatusLabels = {
  'work': '근무 중',
  'late': '지각',
  'no': '기록 없음', // 결근이 아니다(기록 없음 ≠ 결근, 12-07 퍼널 06f)
  'plan': '출근 전',
};

List<BoardJson> boardWeekDays(BoardJson data) {
  final records = boardRows(data['records']);
  if (records.isNotEmpty) return records;
  final direct = boardRows(data['days']);
  if (direct.isNotEmpty) return direct;
  return [
    for (final p in boardRows(data['people']))
      for (final d in boardRows(p['days'])) {'name': p['name'], ...d},
  ];
}

bool boardNeedsReview(BoardJson day) =>
    (day['reasons'] as List?)?.isNotEmpty == true;

int boardReviewCount(BoardJson records) =>
    boardWeekDays(records).where(boardNeedsReview).length;

String previousMonday(DateTime day) =>
    ariYmd(day.subtract(Duration(days: day.weekday + 6)));

class AriBoardService {
  const AriBoardService();

  Future<BoardJson> request(
    String method,
    String path, [
    BoardJson? body,
  ]) async {
    final uri = Uri.parse('$baseUrl/api/ari$path');
    final response = switch (method) {
      'GET' => await AuthenticatedHttpClient.get(uri),
      'POST' => await AuthenticatedHttpClient.postJson(uri, body: body),
      'PATCH' => await AuthenticatedHttpClient.patchJson(uri, body: body),
      'DELETE' => await AuthenticatedHttpClient.delete(uri),
      _ => throw ArgumentError(method),
    };
    if (response.statusCode == 404 && method == 'GET') return {};
    BoardJson data = {};
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes)) as BoardJson;
    } on FormatException {
      throw AriException('근무 정보를 불러오지 못했어요.');
    }
    if (response.statusCode >= 300) {
      if (data['code'] == 'WORK_TAB_PAID') throw WorkTabPaid(data);
      throw AriException(data['message'] ?? '근무 정보를 저장하지 못했어요.', data['code'], boardRows(data['conflicts']));
    }
    return data;
  }

  Future<BoardJson> sites() => request('GET', '/sites');
  Future<BoardJson> today(String day) =>
      request('GET', '/board/today?date=$day');
  Future<BoardJson> week(String monday) =>
      request('GET', '/board/week?from=$monday');
  Future<BoardJson> attendance(String range, String date, [int? site]) =>
      request('GET', '/attendance?range=$range&date=$date${_site(site)}');
  static String _site(int? site) => site == null ? '' : '&site_id=$site';
  Future<BoardJson> records(String day, int? site) => request(
    'GET',
    '/board/records?date=$day${_site(site)}',
  );
  Future<BoardJson> weekRecords(String monday) =>
      request('GET', '/board/week-records?monday=$monday');
  Future<BoardJson> confirmRecords(List<BoardJson> items) =>
      request('POST', '/records/confirm', {'items': items});
  String exportPath(String from, String to, String by, [int? site]) =>
      '/board/export?from=$from&to=$to&by=$by${_site(site)}';
  Future<Uint8List> exportRecords(String from, String to, String by, [int? site]) async {
    final response = await AuthenticatedHttpClient.get(
      Uri.parse('$baseUrl/api/ari${exportPath(from, to, by, site)}'),
    );
    // 옛 서버는 site_id를 무시하고 모든 현장을 준다 — 확인 머리글이 다르면 파일을 넘기지 않는다
    if (site != null && response.statusCode < 300 && response.headers['x-site-id'] != '$site') {
      throw AriException('이 현장 기록만 따로 받지 못했어요. 모든 현장으로 바꾸면 받을 수 있어요.', 'SITE_NOT_CONFIRMED');
    }
    if (response.statusCode == 402) {
      final m = jsonDecode(utf8.decode(response.bodyBytes));
      if (m is Map && m['code'] == 'WORK_TAB_PAID') throw WorkTabPaid(m);
    }
    if (response.statusCode >= 300) {
      throw AriException('기록을 받지 못했어요. 다시 해 주세요.');
    }
    return response.bodyBytes;
  }

  /// 근무 칸 요금 상태 {allowed, reason, staff_count, limit, free_days_left, trial_ends_on, plan} — 홈 '무료 기간 D-N'
  Future<BoardJson> plan() => request('GET', '/work-tab/plan');
  Future<BoardJson> pay(String from, String to, bool bySite, [int? site]) => request(
    'GET',
    '/board/pay?from=$from&to=$to&by=${bySite ? 'site' : 'person'}${_site(site)}',
  );
  Future<BoardJson> publish(String from) =>
      request('POST', '/week/publish', {'from': from});
  Future<BoardJson> staff(String status) =>
      request('GET', '/staff?status=$status');
  Future<BoardJson> staffDetail(int id) => request('GET', '/staff/$id');
  Future<BoardJson> updateStaff(int id, BoardJson fields) =>
      request('PATCH', '/staff/$id', fields);
  Future<BoardJson> copySlots(String source, String target, String unit) =>
      request('POST', '/slots/copy', {
        'source_from': source,
        'target_from': target,
        'unit': unit,
      });
  Future<BoardJson> update(int id, BoardJson fields) =>
      request('PATCH', '/slots/$id', fields);
  Future<BoardJson> remove(int id) => request('DELETE', '/slots/$id');
  Future<BoardJson> addSite(String name, String address) =>
      request('POST', '/sites', {'name': name, 'address': address});
  /// 현장까지 한 번에 — 따로 고치면 반복 근무의 다음 주가 현장 없이 생긴다
  Future<void> addSlot(BoardJson fields, int? site) => request('POST', '/slots', {
    ...fields,
    if (site != null && site > 0) 'site_id': site,
    'defer_notify': true,
  });

  /// 반복 근무를 [from]부터 계속 바꾼다. 지난 기록은 서버가 남긴다
  Future<BoardJson> updateSchedule(int id, String from, BoardJson fields) =>
      request('PATCH', '/schedules/$id', {'from_date': from, ...fields});

  Future<BoardJson> candidates(int assignment) =>
      request('GET', '/assignments/$assignment/candidates');
  Future<BoardJson> ask(int slot, int? assignment, List<BoardJson> people) {
    final staff = [
      for (final p in people)
        if (p['staff_id'] != null) p['staff_id'],
    ];
    return assignment == null
        ? request('POST', '/slots/$slot/ask', {'staff_ids': staff})
        : request('POST', '/assignments/$assignment/replace', {
            'staff_ids': staff,
            'worker_ids': [
              for (final p in people)
                if (p['staff_id'] == null) p['worker_id'],
            ],
          });
  }
}

int? confirmedBase(Map record) =>
    record['pay_status'] == 'ok' &&
        (record['pay_type'] == null || record['pay_type'] == '시급') &&
        record['pay_krw'] is num
    ? (record['pay_krw'] as num).toInt()
    : null;
