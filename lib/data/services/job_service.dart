// job_service.dart
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../models/job.dart';
import 'package:iljujob/config/constants.dart';
import 'package:flutter/foundation.dart';
import 'dart:async';
import 'authenticated_http_client.dart';
import 'job_photos.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 서버가 code 를 실어 보낸 4xx — 사장님에게 그대로 보여줘야 하는 사유다.
/// (긴급호출 후보 부족, 이용권 없음, 최저시급 미달 …)
/// code 없는 4xx/5xx 는 개발용 문구라 이 예외로 만들지 않는다.
class JobPostException implements Exception {
  final String code;
  final String message;
  const JobPostException(this.code, this.message);
  @override
  String toString() => 'JobPostException($code): $message';
}

const _photosTooLarge = JobPostException(
  'JOB_IMAGES_TOO_LARGE',
  '사진 용량이 커요. 사진을 몇 장 빼거나 더 작은 사진으로 바꿔 주세요.',
);

Future<List<JobPhoto>> _uploadPhotos(List<File> files) async {
  if (files.length > 10) {
    throw const JobPostException('JOB_IMAGE_COUNT', '사진은 10장까지 올릴 수 있어요.');
  }
  try {
    return await prepareJobPhotos(files) ?? (throw _photosTooLarge);
  } on FileSystemException {
    throw const JobPostException('JOB_IMAGE_MISSING', '불러올 수 없는 사진이 있어요. 사진을 다시 선택해 주세요.');
  }
}

// ════════════════════════════════════════════════════════
//  날짜/시간 유틸 (static 클래스 외부에 top-level로 정의)
// ════════════════════════════════════════════════════════

final _reHm = RegExp(r'^(\d{1,2}):(\d{1,2})$');
final _reYmd = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// "HH:mm" 형식으로 정규화
/// "9:5" / "09:5" / "9:05" → "09:05"
String _toHm(dynamic v) {
  if (v == null) return '';
  final s = v.toString().trim();
  if (s.isEmpty) return '';
  final m = _reHm.firstMatch(s);
  if (m == null) return s;
  final h = int.tryParse(m.group(1)!) ?? 0;
  final n = int.tryParse(m.group(2)!) ?? 0;
  return '${h.toString().padLeft(2, '0')}:${n.toString().padLeft(2, '0')}';
}

/// "YYYY-MM-DD" 형식으로 정규화
/// ✅ FIX: 로컬 날짜 기준으로 변환 (UTC 변환 후 자르기 제거)
///         자정 근처에 KST와 UTC 날짜가 달라지는 버그 방지
String _toYmd(dynamic v) {
  if (v == null) return '';
  if (v is DateTime) {
    // ✅ toLocal()로 변환 후 날짜 추출 (UTC → KST 날짜 불일치 방지)
    final local = v.isUtc ? v.toLocal() : v;
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }
  final s = v.toString().trim();
  // 이미 YYYY-MM-DD 형식이면 그대로
  if (_reYmd.hasMatch(s)) return s;
  // 그 외: 파싱해서 로컬 기준 YYYY-MM-DD로
  try {
    final dt = DateTime.parse(s);
    final local = dt.isUtc ? dt.toLocal() : dt;
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  } catch (_) {
    return s;
  }
}

/// bool → '1' / '0'
String _boolTo01(dynamic v) {
  if (v is bool) return v ? '1' : '0';
  if (v == 1 || v == '1' || v == 'true' || v == 'TRUE') return '1';
  if (v == 0 || v == '0' || v == 'false' || v == 'FALSE') return '0';
  return v?.toString() ?? '';
}

// ════════════════════════════════════════════════════════
//  JobService
// ════════════════════════════════════════════════════════
class NoPassException implements Exception {
  const NoPassException();
  @override
  String toString() => 'NoPassException';
}

class JobService {
  static String encodeDeleteImageUrls(List<String> urls) => jsonEncode(
    urls.map((url) => url.trim()).where((url) => url.isNotEmpty).toList(),
  );

  // ✅ FIX: _parseDateToLocal 제거
  //    - 원래 인스턴스 메서드로 정의되어 static 클래스 내에서 호출 불가
  //    - job.dart의 _parseServerDateTimeUtc / _parseDateOnlyUtcFromKST 로 일원화됨
  //    - 이 클래스에서 날짜 파싱이 필요한 경우 top-level 유틸(_toYmd) 사용

  // ─── 1. 공고 리스트 조회 ─────────────────────────────
  static Future<List<Job>> fetchJobs({
    int? clientId,
    double? lat,
    double? lng,
    double? radiusKm,
    // 목록 보기 방식: 'near'(반경, 기본) · 'region'(시·도/시·군·구) · 'nationwide'.
    // 안 보내면 서버는 지금처럼 반경으로 거른다(구버전 호환).
    String? scope,
    String? sido,
    String? sigungu,
    // false면 토큰 없이 순수 GET — 로그인 전 화면이 401로 세션을 지우지 않게(첫 화면 미리보기)
    bool authenticated = true,
  }) async {
    final String base =
        (clientId != null)
            ? '$baseUrl/api/client/jobs'
            : '$baseUrl/api/job/jobs';

    final qp = <String, String>{
      if (clientId != null) 'clientId': '$clientId',
      'page': '1',
      'size': '50',
      'order': 'publish_at_desc_id_desc',
      if (clientId == null &&
          lat != null &&
          lng != null &&
          lat != 0.0 &&
          lng != 0.0) ...{
        'lat': lat.toStringAsFixed(6),
        'lng': lng.toStringAsFixed(6),
        'radiusKm': (radiusKm ?? 30).toStringAsFixed(0),
      },
      if (clientId == null && scope != null && scope != 'near') 'scope': scope,
      if (clientId == null && scope == 'region' && (sido ?? '').isNotEmpty)
        'sido': sido!,
      if (clientId == null && scope == 'region' && (sigungu ?? '').isNotEmpty)
        'sigungu': sigungu!,
      '_ts': DateTime.now().millisecondsSinceEpoch.toString(),
    };

    final uri = Uri.parse(base).replace(queryParameters: qp);

    final headers = <String, String>{
      'Accept': 'application/json',
      'Cache-Control': 'no-cache',
      'Pragma': 'no-cache',
    };

    if (kDebugMode) debugPrint('[API/jobs] GET $uri');
    final sw = Stopwatch()..start();
    http.Response response;
    try {
      response = await (authenticated
              ? AuthenticatedHttpClient.get(uri, headers: headers)
              : http.get(uri, headers: headers))
          .timeout(Duration(seconds: authenticated ? 8 : 6));
    } on TimeoutException {
      throw Exception('공고 불러오기 타임아웃');
    } catch (e) {
      throw Exception('공고 불러오기 중 오류 발생');
    } finally {
      sw.stop();
    }

    if (response.statusCode != 200) {
      throw Exception('공고 불러오기 실패 (status: ${response.statusCode})');
    }

    final decoded = json.decode(response.body);
    List<dynamic> jsonList;
    if (decoded is List) {
      jsonList = decoded;
    } else if (decoded is Map && decoded['content'] is List) {
      jsonList = List<dynamic>.from(decoded['content'] as List);
    } else if (decoded is Map && decoded['data'] is List) {
      jsonList = List<dynamic>.from(decoded['data'] as List);
    } else {
      throw Exception('예상치 못한 응답 형식');
    }

    final jobs = <Job>[];
    for (final m in jsonList.whereType<Map<String, dynamic>>()) {
      try {
        jobs.add(Job.fromJson(m));
      } catch (e) {
        if (kDebugMode) debugPrint('[JobService] Job.fromJson 실패: $e');
      }
    }

    // ✅ 안전 정렬: publishAt(없으면 createdAt) DESC → id DESC
    jobs.sort((a, b) {
      final ap =
          a.publishAt ??
          a.createdAt ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      final bp =
          b.publishAt ??
          b.createdAt ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      final c1 = bp.compareTo(ap);
      if (c1 != 0) return c1;

      int ai, bi;
      try {
        ai = (a.id is int) ? a.id as int : int.parse(a.id.toString());
      } catch (_) {
        ai = 0;
      }
      try {
        bi = (b.id is int) ? b.id as int : int.parse(b.id.toString());
      } catch (_) {
        bi = 0;
      }

      return bi.compareTo(ai);
    });

    return jobs;
  }

  /// 여러 날의 지원 조건은 기존 등록 API로 보내면 날짜 범위로 바뀐다.
  /// 결제 전에 확인하고, 실제 저장도 별도 경로로 보내 구서버로의 유실을 막는다.
  static Future<bool> supportsPostingDates() async {
    try {
      final response = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/job/posting-dates'),
      ).timeout(const Duration(seconds: 6));
      return response.statusCode == 200 &&
          jsonDecode(response.body)['postingDates'] == true;
    } catch (_) {
      return false;
    }
  }

  // ─── 2. 공고 등록 (이미지 + 요일 + 위치 위경도 포함) ──
  static Future<Map<String, dynamic>> postJobWithImages({
    required String title,
    required String category,
    String? categoryMajor,
    String? categorySub,
    required String location,
    required String locationCity,
    required String startDate,
    required String endDate,
    required String startTime,
    required String endTime,
    bool isTimeNegotiable = false,
    bool allowPhoneApply = false,
    required String payType,
    required int pay,
    required String description,
    required int clientId,
    required bool isScheduled,
    String? weekdays,
    double? lat,
    double? lng,
    List<File> images = const [],
    String?
    publishAt, // ✅ UTC ISO 문자열 (post_job_form에서 toUtc().toIso8601String()으로 전달)
    bool isSameDayPay = false,
    required bool isPaid,
    bool isAgency = false,
    String? agencyPhone,
    String? agencyEmail,
    String? agencyNote,
    bool externalApplyEnabled = false,
    String? externalApplyUrl,
    String externalApplyLabel = '자세히 보고 신청하기',
    // 장기 공고 전용
    String jobType = 'short',
    bool isAlwaysOpen = false,
    int? workDaysPerWeek,
    String? requiredCerts,
    String? welfare,
    String? passType, // 'instant' | 'urgent'
    bool isNationwide = false,
    List<JobLocation> locations = const [],
    String? requestId,
    // 서버가 급여 단위를 되물었을 때(PAY_UNIT_SUSPECT) 사장님이 "맞다"고 한 경우에만 true.
    bool payUnitConfirmed = false,
    // 서버 되묻기 칸(post_check_sheet.dart: fairness_check·…_confirmed·company_name, 12-15 제품 1549)
    Map<String, String> extraFields = const {},
    // AI 지원자 응대 설정 — 유료 공고 + 공고 정보 충분할 때만 보낸다(서버가 다시 확인)
    Map<String, dynamic>? aiReply,
    Map<String, dynamic>? phoneInterview, // AI 전화 면접 {call, extraQuestion} — 서버가 시범 사장님만 받는다
    // 선택 항목 (2026-11) — 상세 주소·모집 인원·휴게시간(분)
    String? locationDetail,
    int? headcount,
    int? headcountPerDay, // 단기 여러 날에서만, headcount와 같은 값
    List<String>? postingDates,
    String? attendanceRule,
    int? breakMinutes,
  }) async {
    final dated = postingDates != null || attendanceRule != null;
    if (dated &&
        (postingDates == null ||
            postingDates.length < 2 ||
            !const {'any', 'all'}.contains(attendanceRule))) {
      throw const JobPostException('BAD_POSTING_DATES', '근무일과 지원 조건을 다시 확인해 주세요.');
    }
    final uri = Uri.parse(
      '$baseUrl/api/job/${dated ? 'post_job/dated' : 'post_job'}',
    );
    final photos = await _uploadPhotos(images);

    Future<http.MultipartRequest> buildRequest(String token) async {
      if (token.isEmpty) {
        throw const AuthSessionExpiredException();
      }
      final request =
          http.MultipartRequest('POST', uri)
            ..headers['Authorization'] = 'Bearer $token'
            ..fields.addAll({
              'title': title.trim(),
              'category': category.trim(),
              if (categoryMajor != null && categoryMajor.isNotEmpty)
                'category_major': categoryMajor.trim(),
              if (categorySub != null && categorySub.isNotEmpty)
                'category_sub': categorySub.trim(),
              'location': location.trim(),
              'location_city': locationCity.trim(),
              'start_date': startDate, // ✅ 이미 YYYY-MM-DD 로컬 기준
              'end_date': endDate, // ✅ 이미 YYYY-MM-DD 로컬 기준
              'start_time': startTime,
              'end_time': endTime,
              if (isTimeNegotiable) 'is_time_negotiable': '1',
              if (allowPhoneApply) 'allow_phone_apply': '1',
              'pay_type': payType,
              'pay': pay.toString(),
              'description': description.trim(),
              'client_id': clientId.toString(),
              'is_same_day_pay': isSameDayPay ? '1' : '0',
              if (weekdays != null && weekdays.isNotEmpty) 'weekdays': weekdays,
              if (lat != null) 'lat': lat.toString(),
              if (lng != null) 'lng': lng.toString(),
              'is_agency': isAgency ? '1' : '0',
              'is_nationwide': isNationwide ? '1' : '0',
              if (aiReply != null) 'ai_reply': jsonEncode(aiReply),
              if (phoneInterview != null) 'phone_interview': jsonEncode(phoneInterview),
              if (locationDetail != null && locationDetail.trim().isNotEmpty)
                'location_detail': locationDetail.trim(),
              if (headcount != null) 'headcount': '$headcount',
              if (headcountPerDay != null) 'headcount_per_day': '$headcountPerDay',
              if (postingDates != null) 'posting_dates': jsonEncode(postingDates),
              if (attendanceRule != null) 'attendance_rule': attendanceRule,
              if (breakMinutes != null) 'break_minutes': '$breakMinutes',
              // 추가 근무지. 서버가 job_locations로 저장해 각 지역 목록에 노출한다.
              if (locations.isNotEmpty)
                'locations': jsonEncode(
                  locations.map((l) => l.toJson()).toList(),
                ),
              if (requestId != null && requestId.isNotEmpty)
                'request_id': requestId,
              if (payUnitConfirmed) 'pay_unit_confirmed': '1',
              ...extraFields,
              // 장기 공고 전용
              'job_type': jobType,
              if (jobType == 'long') 'is_always_open': isAlwaysOpen ? '1' : '0',
              if (jobType == 'long' && workDaysPerWeek != null)
                'work_days_per_week': workDaysPerWeek.toString(),
              if (jobType == 'long' &&
                  requiredCerts != null &&
                  requiredCerts.isNotEmpty)
                'required_certs': requiredCerts,
              if (jobType == 'long' && welfare != null && welfare.isNotEmpty)
                'welfare': welfare,
              if (agencyPhone != null && agencyPhone.trim().isNotEmpty)
                'agency_phone': agencyPhone.trim(),
              if (agencyEmail != null && agencyEmail.trim().isNotEmpty)
                'agency_email': agencyEmail.trim(),
              if (agencyNote != null && agencyNote.trim().isNotEmpty)
                'agency_note': agencyNote.trim(),
              'external_apply_enabled':
                  (isPaid && externalApplyEnabled) ? '1' : '0',
              if (isPaid && externalApplyEnabled && externalApplyUrl != null)
                'external_apply_url': externalApplyUrl.trim(),
              if (isPaid && externalApplyEnabled)
                'external_apply_label': externalApplyLabel.trim(),
            });

      // ✅ FIX: 예약 공개 시각은 UTC ISO 문자열로 전달 (서버에서 파싱)
      if (publishAt != null && publishAt.isNotEmpty) {
        request.fields['publish_at'] = publishAt;
        if (kDebugMode) debugPrint('[JobService] 예약 공개 시각(UTC): $publishAt');
      }

      request.fields['is_paid'] = isPaid ? '1' : '0';
      if (passType != null && passType.isNotEmpty) {
        request.fields['pass_type'] = passType;
      }

      for (final photo in photos) {
        request.files.add(await photo.part());
      }
      if (request.contentLength > 16 * 1024 * 1024) throw _photosTooLarge;
      return request;
    }

    final resp = await AuthenticatedHttpClient.sendMultipart(
      buildRequest,
    ).timeout(const Duration(seconds: 45));
    final body = await resp.stream.bytesToString().timeout(
      const Duration(seconds: 45),
    );

    if (resp.statusCode == 413) throw _photosTooLarge;
    if (resp.statusCode != 200) {
      debugPrint('❌ POST /post_job 실패: ${resp.statusCode} | $body');
      try {
        final j = jsonDecode(body) as Map<String, dynamic>;
        final code = j['code'];
        final msg = j['message'];
        if (code is String &&
            code.isNotEmpty &&
            msg is String &&
            msg.isNotEmpty) {
          throw JobPostException(code, msg);
        }
      } on JobPostException {
        rethrow;
      } catch (_) {
        // 본문이 JSON 이 아니거나 code 가 없으면 아래 일반 예외로 떨어진다.
      }
      throw Exception('HTTP_${resp.statusCode}: $body');
    }

    if (kDebugMode) debugPrint('[JobService] 공고 등록 성공: $body');
    try {
      return jsonDecode(body) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  // ─── 3. 공고 상세 조회 (ID로) ─────────────────────────
  static Future<Job> fetchJobById(String id) async {
    final uri = Uri.parse('$baseUrl/api/job/$id');
    final response = await http.get(uri);

    if (response.statusCode == 200) {
      return Job.fromJson(jsonDecode(response.body));
    } else {
      throw Exception('공고 정보를 불러오지 못했습니다');
    }
  }

  // ─── 4. 공고 수정 (단순 JSON) ─────────────────────────
  static Future<void> updateJob(String id, Map<String, dynamic> data) async {
    final uri = Uri.parse('$baseUrl/api/job/$id');
    final response = await AuthenticatedHttpClient.putJson(uri, body: data);

    if (response.statusCode != 200) {
      throw Exception('공고 수정 실패');
    }
  }

  // ─── 5. 공고 삭제 ─────────────────────────────────────
  static Future<void> deleteJob(String jobId) async {
    final uri = Uri.parse('$baseUrl/api/job/delete/$jobId');
    final response = await AuthenticatedHttpClient.delete(uri);

    if (response.statusCode != 200) {
      throw Exception('공고 삭제 실패');
    }
  }

  // ─── 6. 공고 수정 (이미지 포함) ───────────────────────
  static Future<void> updateJobWithImages({
    required String id,
    required Map<String, dynamic> data,
    List<File> newImages = const [],
    List<String> deleteImageUrls = const [],
  }) async {
    final uri = Uri.parse('$baseUrl/api/job/update/$id');
    final photos = await _uploadPhotos(newImages);

    // ── 데이터 정규화 ────────────────────────────────────
    final normalized = Map<String, dynamic>.from(data);

    // camelCase ↔ snake_case 미러링
    void mirror(String a, String b) {
      final av = normalized[a];
      final bv = normalized[b];
      if ((av == null || (av is String && av.isEmpty)) &&
          (bv != null && (bv is! String || bv.isNotEmpty))) {
        normalized[a] = bv;
      }
      if ((bv == null || (bv is String && bv.isEmpty)) &&
          (av != null && (av is! String || av.isNotEmpty))) {
        normalized[b] = av;
      }
    }

    mirror('start_time', 'startTime');
    mirror('end_time', 'endTime');
    mirror('start_date', 'startDate');
    mirror('end_date', 'endDate');
    mirror('pay_type', 'payType');
    mirror('location_city', 'locationCity');
    mirror('publish_at', 'publishAt');
    mirror('pinned_until', 'pinnedUntil');
    mirror('premium_until', 'premiumUntil');
    mirror('expires_at', 'expiresAt');
    mirror('is_same_day_pay', 'isSameDayPay');
    mirror('is_certified_company', 'isCertifiedCompany');
    mirror('is_paid', 'isPaid');
    mirror('external_apply_enabled', 'externalApplyEnabled');
    mirror('external_apply_url', 'externalApplyUrl');
    mirror('external_apply_label', 'externalApplyLabel');

    // 시간 정규화 ("HH:mm")
    for (final key in ['start_time', 'end_time', 'startTime', 'endTime']) {
      if (normalized.containsKey(key)) {
        normalized[key] = _toHm(normalized[key]);
      }
    }

    // ✅ FIX: 날짜 정규화 — 로컬 기준 YYYY-MM-DD
    for (final key in ['start_date', 'end_date', 'startDate', 'endDate']) {
      if (normalized.containsKey(key)) {
        normalized[key] = _toYmd(normalized[key]);
      }
    }

    // bool → 1/0
    for (final key in [
      'is_paid',
      'isPaid',
      'is_same_day_pay',
      'isSameDayPay',
      'is_certified_company',
      'isCertifiedCompany',
      'external_apply_enabled',
      'externalApplyEnabled',
    ]) {
      if (normalized.containsKey(key)) {
        normalized[key] = _boolTo01(normalized[key]);
      }
    }

    // ✅ FIX: publish_at / publishAt은 UTC ISO 문자열 그대로 전달
    //         (이미 toUtc().toIso8601String()으로 변환된 값)
    //         별도 변환 없이 서버로 그대로 전송

    // 빈 값은 제거 (기존 값 훼손 방지)
    normalized.removeWhere(
      (k, v) => v == null || (v is String && v.trim().isEmpty),
    );

    Future<http.MultipartRequest> buildRequest(String token) async {
      if (token.isEmpty) {
        throw const AuthSessionExpiredException();
      }
      final req =
          http.MultipartRequest('POST', uri)
            ..headers['Authorization'] = 'Bearer $token'
            ..headers['Accept'] = 'application/json';

      // 필드 채우기
      normalized.forEach(
        (k, v) =>
            req.fields[k] =
                (v is List || v is Map) ? jsonEncode(v) : v.toString(),
      );

      // MultipartRequest.fields 는 같은 키를 여러 번 보존하지 않으므로 JSON 배열 하나로 보낸다.
      if (deleteImageUrls.any((url) => url.trim().isNotEmpty)) {
        req.fields['delete_image_urls'] = encodeDeleteImageUrls(
          deleteImageUrls,
        );
      }

      // 새 이미지
      for (final photo in photos) {
        req.files.add(await photo.part());
      }
      if (req.contentLength > 16 * 1024 * 1024) throw _photosTooLarge;
      return req;
    }

    final streamed = await AuthenticatedHttpClient.sendMultipart(buildRequest);
    final resBody = await streamed.stream.bytesToString();

    if (streamed.statusCode == 413) throw _photosTooLarge;
    if (streamed.statusCode != 200) {
      throw Exception('공고 수정 실패 (${streamed.statusCode}) | $resBody');
    }
  }

  // ─── 7. 북마크된 공고 목록 ────────────────────────────
  static Future<List<Job>> fetchBookmarkedJobs(int userId) async {
    final response = await http.get(
      Uri.parse('$baseUrl/api/bookmark/list?userId=$userId'),
    );

    if (response.statusCode == 200) {
      final List<dynamic> jsonData = jsonDecode(response.body);
      return jsonData.map((json) => Job.fromJson(json)).toList();
    } else {
      throw Exception('Failed to load bookmarked jobs');
    }
  }

  // ─── 8. 알림 클릭 시 공고 상세 조회 (토큰 포함) ───────
  static Future<Job?> fetchJobByIdWithToken(int jobId, String token) async {
    try {
      final uri = Uri.parse('$baseUrl/api/job/$jobId');
      final response = await http.get(
        uri,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );

      if (response.statusCode == 200) {
        return Job.fromJson(jsonDecode(response.body));
      } else {
        debugPrint('❌ 공고 조회 실패: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('❌ 예외 발생: $e');
    }
    return null;
  }

  /// 알림의 공고 ID는 서버에서 현재 로그인한 사장님 소유인지 다시 검사한다.
  static Future<Job?> fetchRepostSource({int? jobId}) async {
    final uri = jobId == null
        ? Uri.parse('$baseUrl/api/job/my-jobs?page=1&limit=1')
        : Uri.parse('$baseUrl/api/job/$jobId/repost-source');
    final response = await AuthenticatedHttpClient.get(uri).timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) return null;
    final decoded = jsonDecode(response.body);
    final source = jobId == null
        ? (decoded['jobs'] as List?)?.firstOrNull
        : decoded;
    if (source is! Map<String, dynamic>) return null;
    return Job.fromJson(source);
  }

  // ─── 9. 즉시 게시 ─────────────────────────────────────
  static Future<void> publishNow(int jobId, {String passType = 'instant'}) async {
    final uri = Uri.parse('$baseUrl/api/job/$jobId/publish-now');
    final resp = await AuthenticatedHttpClient.postJson(uri, body: {'pass_type': passType});

    if (resp.statusCode == 402) {
      throw const NoPassException();
    }
    if (resp.statusCode != 200) {
      throw Exception('바로 공개 실패 HTTP ${resp.statusCode}: ${resp.body}');
    }
  }

  // ─── Phase 2: 결제 전 가능 구직자 수 ─────────────────────
  static Future<int> fetchAvailableWorkersCount({
    required double lat,
    required double lng,
    int radiusM = 5000,
  }) async {
    final uri = Uri.parse('$baseUrl/api/job/available-workers-count').replace(
      queryParameters: {
        'lat': lat.toString(),
        'lng': lng.toString(),
        'radius': radiusM.toString(),
      },
    );
    final resp = await http.get(uri).timeout(const Duration(seconds: 5));
    if (resp.statusCode == 200) {
      return (jsonDecode(resp.body)['count'] as num).toInt();
    }
    return 0;
  }

  /// 이번 달 무료 등록 잔여. 조회 실패 시 null — "0건 남음"과 구분해야 한다.
  /// null 이면 막지 않는다(서버가 최종 판정한다).
  static Future<({int limit, int used, int remaining})?>
  fetchFreeQuota() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final clientId = prefs.getInt('userId');
      if (clientId == null || clientId <= 0) return null;
      final res = await AuthenticatedHttpClient.get(
        Uri.parse(
          '$baseUrl/api/job/free-post-usage',
        ).replace(queryParameters: {'clientId': '$clientId'}),
        headers: {'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final d = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      return (
        limit: int.tryParse('${d['limit'] ?? 0}') ?? 0,
        used: int.tryParse('${d['used'] ?? 0}') ?? 0,
        remaining: int.tryParse('${d['remaining'] ?? 0}') ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}
