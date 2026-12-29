// lib/models/job.dart
import 'dart:convert'; // jsonDecode용
import 'dart:math' as math;

import '../../utils/date_ymd.dart';
import '../../config/job_categories.dart';
import '../../utils/work_days.dart';

/// 현장 달력의 연·월·일. 기간의 첫날과 끝날 사이에 빈 날짜가 있을 수 있다.
class PostingDays {
  final List<DateTime> days;
  final bool allRequired;

  PostingDays._(this.days, this.allRequired);

  static PostingDays? fromJson(Map<String, dynamic> json) {
    final rule = json['attendance_rule'];
    if (rule != 'all' && rule != 'any') return null;
    Object? raw = json['posting_dates'];
    if (raw is String) {
      try {
        raw = jsonDecode(raw);
      } on FormatException {
        return null;
      }
    }
    if (raw is! List || raw.length < 2 || raw.length > 366) return null;
    final days = <DateTime>[];
    for (final item in raw) {
      if (item is! String || item.length != 10) return null;
      final day = DateTime.tryParse(item);
      if (day == null || toYmd(day) != item || (days.isNotEmpty && !day.isAfter(days.last))) {
        return null;
      }
      days.add(day);
    }
    return PostingDays._(List.unmodifiable(days), rule == 'all');
  }

  static String _label(DateTime d) => '${d.month}/${d.day}(${'월화수목금토일'[d.weekday - 1]})';

  bool contains(DateTime date) => days.contains(DateTime(date.year, date.month, date.day));
  String get ruleLabel => allRequired ? '모든 날 필수' : '하루만도 가능';
  String get shortLabel {
    if (days.length > 3 && pattern.weeks > 0) {
      final extra = pattern.missing.isEmpty ? '' : ' · 일부 제외';
      return '${days.first.month}/${days.first.day}~${days.last.month}/${days.last.day} · $weeklyLabel$extra · $ruleLabel';
    }
    final dates = days.length > 3
        ? '${_label(days.first)} 외 ${days.length - 1}일'
        : days.map(_label).join(' · ');
    return '$dates · $ruleLabel';
  }

  String get fullLabel => '${days.map(_label).join(', ')}\n$ruleLabel';

  // 유한 반복도 서버에는 실제 날짜만 저장한다. 요일 합집합을 모든 주의
  // 근무일로 오인하지 않도록 처음부터 끝까지 대조하고, 빠진 날을 표시한다.
  late final pattern = _pattern();
  ({Set<int> weekdays, List<DateTime> missing, int weeks}) _pattern() {
    const irregular = (weekdays: <int>{}, missing: <DateTime>[], weeks: 0);
    final expected = {for (final day in days) day.weekday};
    final actual = days.toSet();
    final missing = <DateTime>[];
    int span = 0;
    for (var d = days.first; !d.isAfter(days.last); d = DateTime(d.year, d.month, d.day + 1)) {
      span++;
      if (expected.contains(d.weekday) && !actual.contains(d)) missing.add(d);
    }
    final weeks = (span / 7).ceil();
    if (weeks < 2 || missing.length > 12 || missing.length * 4 > days.length ||
        expected.any((w) => days.where((d) => d.weekday == w).length < 2)) {
      return irregular;
    }
    return (weekdays: Set<int>.unmodifiable(expected), missing: List<DateTime>.unmodifiable(missing), weeks: weeks);
  }

  String get workerRule => allRequired ? '모든 날 근무 필수' : '하루만 해도 돼요';
  String get workerLabel {
    final rule = workerRule;
    if (days.length <= 3) return '${days.map(_label).join(', ')}\n$rule';
    final p = pattern;
    if (p.weeks == 0) {
      return '${_label(days.first)}, ${_label(days[1])} 외 ${days.length - 2}일\n${_label(days.last)}까지 총 ${days.length}일\n$rule';
    }
    final except = p.missing.isEmpty ? '' : '\n${p.missing.map((d) => "${d.month}/${d.day}").join(", ")} 제외';
    return '${_label(days.first)} ~ ${_label(days.last)}\n$weeklyLabel · ${p.weeks}주 · 총 ${days.length}일$except\n$rule';
  }

  String get weeklyLabel {
    final sorted = pattern.weekdays.toList()..sort();
    return switch (sorted.join()) {
      '12345' => '매주 월~금',
      '1234567' => '매일',
      _ => '매주 ${sorted.map((d) => '월화수목금토일'[d - 1]).join('·')}',
    };
  }

  Map<String, dynamic> toJson() => {
    'posting_dates': days.map(toYmd).toList(),
    'attendance_rule': allRequired ? 'all' : 'any',
  };
}

// ---------- 파서들: 모두 UTC 반환 ----------
DateTime? _parseToUtcAssumingKST(dynamic v) {
  if (v == null) return null;
  final s0 = v.toString().trim();
  if (s0.isEmpty) return null;

  // epoch
  if (RegExp(r'^\d+$').hasMatch(s0)) {
    final n = int.parse(s0);
    return (s0.length >= 13)
        ? DateTime.fromMillisecondsSinceEpoch(n, isUtc: true)
        : DateTime.fromMillisecondsSinceEpoch(n * 1000, isUtc: true);
  }

  // 이미 TZ 있음
  if (RegExp(r'(?:[zZ]|[+\-]\d{2}:\d{2})$').hasMatch(s0)) {
    return DateTime.tryParse(s0)?.toUtc();
  }

  // TZ 없음 → KST로 가정(+09:00) → UTC
  final s = s0.contains('T') ? s0 : s0.replaceFirst(' ', 'T');
  return DateTime.tryParse('$s+09:00')?.toUtc();
}

DateTime? _parseServerDateTimeUtc(dynamic v) {
  if (v == null) return null;
  final s0 = v.toString().trim();
  if (s0.isEmpty) return null;

  // epoch
  if (RegExp(r'^\d+$').hasMatch(s0)) {
    final n = int.parse(s0);
    return (s0.length >= 13)
        ? DateTime.fromMillisecondsSinceEpoch(n, isUtc: true)
        : DateTime.fromMillisecondsSinceEpoch(n * 1000, isUtc: true);
  }

  // TZ 있음
  if (RegExp(r'(?:[zZ]|[+\-]\d{2}:\d{2})$').hasMatch(s0)) {
    return DateTime.tryParse(s0)?.toUtc();
  }

  // TZ 없음 → UTC 간주(Z 붙임)
  final s = s0.contains('T') ? s0 : s0.replaceFirst(' ', 'T');
  return DateTime.tryParse('${s}Z')?.toUtc();
}

/// 날짜만 있는 값(YYYY-MM-DD): "KST 자정"을 의미 → UTC로 변환(전날 15:00 UTC)
DateTime? _parseDateOnlyUtcFromKST(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  if (s.isEmpty) return null;

  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
  if (m == null) {
    // 날짜만이 아니면 KST 가정 파서로 폴백
    return _parseToUtcAssumingKST(s);
  }
  final y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  final d = int.parse(m.group(3)!);
  // KST 00:00 == UTC 전날 15:00
  return DateTime.utc(y, mo, d).subtract(const Duration(hours: 9));
}

/// ✅ 이미지 URL만 따로 모아서 List<String> 으로 만들어주는 헬퍼
List<String> _parseImageUrlsFromJson(Map<String, dynamic> json) {
  final List<String> result = [];

  // 1) 배열 필드들
  final raw1 = json['image_urls'];
  final raw2 = json['imageUrls'];

  if (raw1 is List) {
    result.addAll(raw1.map((e) => e.toString()));
  }
  if (raw2 is List) {
    result.addAll(raw2.map((e) => e.toString()));
  }

  // 2) 단일 URL 필드들(있으면 추가)
  final single =
      json['image_url'] ??
      json['imageUrl'] ??
      json['thumbnail_url'] ??
      json['thumbUrl'];

  if (single != null && single.toString().trim().isNotEmpty) {
    result.add(single.toString());
  }

  // 3) 중복 제거
  return result.toSet().toList();
}

// ---------- 모델 ----------

/// 공고의 추가 근무지. 한 공고가 여러 지역에서 사람을 뽑는 경우
/// (예: 스타필드 고양·수원·제주) 서버가 job_locations로 내려준다.
class JobLocation {
  final String address;
  final String? locationCity;
  final double lat;
  final double lng;

  const JobLocation({
    required this.address,
    this.locationCity,
    required this.lat,
    required this.lng,
  });

  static double _toDouble(dynamic v) {
    if (v is double) return v;
    if (v is int) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0.0;
    return 0.0;
  }

  factory JobLocation.fromJson(Map<String, dynamic> j) => JobLocation(
    address: j['address']?.toString() ?? '',
    locationCity: j['location_city']?.toString(),
    lat: _toDouble(j['lat']),
    lng: _toDouble(j['lng']),
  );

  Map<String, dynamic> toJson() => {
    'address': address,
    'location_city': locationCity,
    'lat': lat,
    'lng': lng,
  };

  bool get hasGeo => lat != 0.0 && lng != 0.0;
}

/// 하버사인 거리(km). 화면마다 따로 갖고 있던 계산을 여기로 모은다 —
/// 목록 필터와 카드 표시가 다른 식을 쓰면 "3km인데 목록에 없다"가 생긴다.
double haversineKm(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180.0;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(lat1)) *
          math.cos(rad(lat2)) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return r * 2 * math.asin(math.min(1.0, math.sqrt(a)));
}

class Job {
  final String id;
  final String? userNumber;
  final String title;
  final String location;
  final String locationCity;
  final String pay;
  final String payType;
  final String startTime;
  final String endTime;
  // 1이면 근무시간 협의 — startTime·endTime 은 빈 값이다.
  final bool isTimeNegotiable;
  final String category;
  late final categoryTerms = searchCategories(category, title);
  late final desiredCategoryText = desiredCategory(category, categoryTerms);
  final String? description;
  final String? company;

  /// 목록 API의 지원자 수(applications). 없으면 0
  final int applicantCount;

  /// 조회수(jobs.view_count). 사장님 '내 공고' 카드용, 없으면 0
  final int viewCount;

  // ✅ 모두 UTC로 보관
  final DateTime? createdAt; // UTC
  /// 내가 이 공고에 지원한 시각(UTC). 지원 목록 API(applications.created_at)에서만 온다.
  /// 공고 생성일(createdAt)과 다르다 — 섞어 쓰면 "지원일"이 공고 올린 날로 표시된다.
  final DateTime? appliedAt;
  final DateTime? startDate; // UTC (KST 자정 의미)
  final DateTime? endDate; // UTC (KST 자정 의미)
  final DateTime? publishAt; // UTC (UI 노출/예약)
  final DateTime? pinnedUntil; // UTC (고정 종료)
  /// '프리미엄' 배지 = 산 상품. 서버가 20km 밖이면 pinned_until을 비워도 이건 남긴다(12-17). 구 서버는 없음 → pinnedUntil로
  final DateTime? premiumUntil;
  final DateTime? expiresAt; // UTC (노출 만료)

  final String? weekdays;
  final double lat;
  final double lng;

  /// 추가 근무지. 비어 있으면 lat/lng 하나짜리 기존 공고다.
  final List<JobLocation> locations;

  /// 전국 공고 — 거리 필터를 통과시킨다.
  final bool isNationwide;
  final List<String> imageUrls;
  final String status;
  final int? chatRoomId;
  final int? clientId;
  final int workerId;
  final bool isSameDayPay;
  final bool isCertifiedCompany;
  final bool isPaid;
  // AI 지원자 응대 켬(유료 공고, jobs.ai_reply_config.enabled)
  final bool aiReplyOn;
  final bool phoneInterview;
  final bool isUrgent;
  final bool isTest; // 시험 계정 공고(서버 is_test) — 공개 전이어도 지원 가능
  final bool isAgency;
  final String? agencyPhone;

  /// 사장님이 켜면 알바생에게 [전화로 지원] — 번호는 지원 API가 지원 기록을 남긴 뒤에만 준다(#270)
  final bool allowPhoneApply;
  final String? agencyEmail;
  final String? agencyNote;
  final bool externalApplyEnabled;
  final String? externalApplyUrl;
  final String? externalApplyLabel;
  final double? matchScore; // 매칭 점수 0~1
  final List<String> matchReasons; // ["가까움", "시간대겹침", "시급상위"]
  final bool zeroApplicantRefunded; // 지원자 0명 이용권 자동 환급 여부

  // 장기 공고 전용
  final String jobType; // 'short' | 'long'
  final bool isAlwaysOpen; // 상시모집
  final int? workDaysPerWeek; // 주 N일
  final String? requiredCerts; // 자격요건
  final String? welfare; // 복리후생

  // 선택 항목 (2026-11) — 옛 공고는 null
  final String? locationDetail; // 상세 주소
  final int? headcount; // 모집 인원
  final PostingDays? postingDays;
  final int? headcountPerDay; // 단기 여러 날 — 날마다 같은 인원(12-25)
  final List<HiringDay>? hiringDays; // 내 공고만. null이면 서버가 날짜별 인원을 모른다
  final int? breakMinutes; // 휴게시간(분)
  /// 답장 대기 — 사장님이 채팅에 한 번도 안 쓴 지원 (내 공고 목록에서만 옴)
  final int unansweredCount;

  Job({
    required this.id,
    this.userNumber,
    required this.title,
    required this.location,
    required this.locationCity,
    required this.pay,
    required this.payType,
    required this.startTime,
    required this.endTime,
    this.isTimeNegotiable = false,
    required this.category,
    this.description,
    this.company,
    this.applicantCount = 0,
    this.viewCount = 0,
    this.createdAt,
    this.appliedAt,
    this.startDate,
    this.endDate,
    this.publishAt,
    this.pinnedUntil,
    this.premiumUntil,
    this.expiresAt,
    this.weekdays,
    required this.lat,
    required this.lng,
    this.locations = const [],
    this.isNationwide = false,
    this.imageUrls = const [],
    required this.status,
    this.chatRoomId,
    this.clientId,
    this.workerId = 0,
    required this.isSameDayPay,
    required this.isCertifiedCompany,
    this.isPaid = true,
    this.aiReplyOn = false,
    this.phoneInterview = false,
    this.isUrgent = false,
    this.isTest = false,
    this.isAgency = false,
    this.agencyPhone,
    this.allowPhoneApply = false,
    this.agencyEmail,
    this.agencyNote,
    this.externalApplyEnabled = false,
    this.externalApplyUrl,
    this.externalApplyLabel,
    this.matchScore,
    this.matchReasons = const [],
    this.zeroApplicantRefunded = false,
    this.jobType = 'short',
    this.isAlwaysOpen = false,
    this.workDaysPerWeek,
    this.requiredCerts,
    this.welfare,
    this.locationDetail,
    this.headcount,
    this.postingDays,
    this.headcountPerDay,
    this.hiringDays,
    this.breakMinutes,
    this.unansweredCount = 0,
  });

  String get workingHours =>
      isTimeNegotiable ? '시간 협의' : '$startTime ~ $endTime';

  // Job 클래스 내부에 추가 (UTC 가정)
  DateTime? get postedAtUtc => publishAt ?? createdAt;
  bool get isScheduled =>
      publishAt != null && publishAt!.isAfter(DateTime.now().toUtc());
  bool get hasExternalApply =>
      isPaid &&
      externalApplyEnabled &&
      (externalApplyUrl?.trim().isNotEmpty ?? false);

  factory Job.fromJson(Map<String, dynamic> json) {
    T? pick<T>(List<String> keys) {
      for (final k in keys) {
        final v = json[k];
        if (v != null) return v as T;
      }
      return null;
    }

    // 정책: 서버 스탬프(created/updated 등)는 UTC, 노출/스케줄(publish/start/end)은 KST 의미
    final publishAtUtc = _parseServerDateTimeUtc(
      json['publish_at'] ?? json['publishAt'],
    );
    final createdAtUtc = _parseServerDateTimeUtc(
      json['created_at'] ?? json['createdAt'],
    );
    final appliedAtUtc = _parseServerDateTimeUtc(
      json['applied_at'] ?? json['appliedAt'],
    );
    final expiresAtUtc = _parseServerDateTimeUtc(
      json['expires_at'] ?? json['expiresAt'],
    );
    final pinnedUntilUtc = _parseServerDateTimeUtc(
      json['pinned_until'] ?? json['pinnedUntil'],
    );
    final hasPremium =
        json.containsKey('premium_until') || json.containsKey('premiumUntil');
    final premiumUntilUtc = hasPremium
        ? _parseServerDateTimeUtc(json['premium_until'] ?? json['premiumUntil'])
        : pinnedUntilUtc;

    final postingDays = PostingDays.fromJson(json);
    final notice = json['posting_notice'];
    final description = json['description'] as String?;
    // 이전 앱·웹에만 필요한 일정 안내는 새 앱의 근무일과 중복해서 보이지 않는다.
    final showStructured = postingDays != null && notice is String &&
        notice.isNotEmpty && (description?.startsWith(notice) ?? false);

    return Job(
      id: json['id']?.toString() ?? '',
      userNumber:
          json['userNumber']?.toString() ?? json['user_number']?.toString(),
      title: json['title'] ?? '',
      location: json['location'] ?? '',
      locationCity: pick<String>(['location_city', 'locationCity']) ?? '',
      pay: json['pay']?.toString() ?? '',
      payType: pick<String>(['pay_type', 'payType']) ?? '일급',
      startTime: pick<String>(['start_time', 'startTime'])?.toString() ?? '',
      endTime: pick<String>(['end_time', 'endTime'])?.toString() ?? '',
      isTimeNegotiable:
          json['is_time_negotiable'] == 1 ||
          json['is_time_negotiable'] == true ||
          json['is_time_negotiable']?.toString() == '1' ||
          json['isTimeNegotiable'] == true,
      category: json['category'] ?? '기타',
      description: showStructured ? description!.substring(notice.length).trimLeft() : description,
      company: json['company'],
      applicantCount: int.tryParse('${json['applicant_count'] ?? 0}') ?? 0,
      viewCount: int.tryParse('${json['view_count'] ?? 0}') ?? 0,

      // ✅ UTC 보관
      publishAt: publishAtUtc,
      createdAt: createdAtUtc,
      appliedAt: appliedAtUtc,
      expiresAt: expiresAtUtc,
      pinnedUntil: pinnedUntilUtc,
      premiumUntil: premiumUntilUtc,

      // 날짜만: KST 자정 의미 → UTC 보관
      startDate: _parseDateOnlyUtcFromKST(pick(['start_date', 'startDate'])),
      endDate: _parseDateOnlyUtcFromKST(pick(['end_date', 'endDate'])),

      weekdays: json['weekdays'],
      lat:
          (() {
            final v = json['lat'];
            if (v is double) return v;
            if (v is int) return v.toDouble();
            if (v is String) return double.tryParse(v) ?? 0.0;
            return 0.0;
          })(),
      lng:
          (() {
            final v = json['lng'];
            if (v is double) return v;
            if (v is int) return v.toDouble();
            if (v is String) return double.tryParse(v) ?? 0.0;
            return 0.0;
          })(),
      locations:
          (json['locations'] as List?)
              ?.whereType<Map>()
              .map((e) => JobLocation.fromJson(Map<String, dynamic>.from(e)))
              .where((l) => l.hasGeo)
              .toList() ??
          const [],
      isNationwide:
          json['is_nationwide'] == 1 ||
          json['is_nationwide'] == true ||
          json['is_nationwide'] == '1',

      // 🔥 여기만 변경됨: 배열 + 단일 URL 모두 처리
      imageUrls: _parseImageUrlsFromJson(json),

      status: json['status'] ?? 'active',
      chatRoomId: () {
        final v = json['chat_room_id'];
        if (v is int) return v;
        if (v is String) return int.tryParse(v);
        return null;
      }(),
      clientId: () {
        final v = json['client_id'];
        if (v is int) return v;
        if (v is String) return int.tryParse(v);
        return null;
      }(),
      workerId: () {
        final v = json['worker_id'];
        if (v is int) return v;
        if (v is String) return int.tryParse(v) ?? 0;
        return 0;
      }(),
      isSameDayPay:
          json['is_same_day_pay'] == 1 || json['is_same_day_pay'] == true,
      isCertifiedCompany:
          json['is_certified_company'] == 1 ||
          json['is_certified_company'] == true,
      isPaid:
          json['is_paid'] == null
              ? true
              : (json['is_paid'] == 1 || json['is_paid'] == true),
      aiReplyOn: _aiReplyOn(json['ai_reply_config']),
      phoneInterview:
          json['phone_interview'] == true ||
          json['phone_interview'] == 1 ||
          json['phoneInterview'] == true ||
          (!json.containsKey('phone_interview') && _phoneCallOn(json['ai_reply_config'])), // 공고별 설정만 오는 사장님 목록
      isUrgent: json['is_urgent'] == 1 || json['is_urgent'] == true,
      isTest: json['is_test'] == true,
      isAgency:
          json['is_agency'] == 1 ||
          json['is_agency'] == true ||
          json['isAgency'] == 1 ||
          json['isAgency'] == true,

      agencyPhone: (json['agency_phone'] ?? json['agencyPhone'])?.toString(),
      allowPhoneApply:
          json['allow_phone_apply'] == 1 || json['allow_phone_apply'] == true,
      agencyEmail: (json['agency_email'] ?? json['agencyEmail'])?.toString(),
      agencyNote: (json['agency_note'] ?? json['agencyNote'])?.toString(),
      externalApplyEnabled:
          json['external_apply_enabled'] == 1 ||
          json['external_apply_enabled'] == true ||
          json['externalApplyEnabled'] == 1 ||
          json['externalApplyEnabled'] == true,
      externalApplyUrl:
          (json['external_apply_url'] ?? json['externalApplyUrl'])?.toString(),
      externalApplyLabel:
          (json['external_apply_label'] ?? json['externalApplyLabel'])
              ?.toString(),

      matchScore: () {
        final v = json['score'] ?? json['matchScore'];
        if (v is num) return v.toDouble();
        if (v is String) return double.tryParse(v);
        return null;
      }(),
      matchReasons: () {
        final v = json['reasons'] ?? json['matchReasons'];
        if (v is List) return v.map((e) => e.toString()).toList();
        if (v is String) {
          try {
            final parsed = jsonDecode(v);
            if (parsed is List) return parsed.map((e) => e.toString()).toList();
          } catch (_) {}
        }
        return <String>[];
      }(),
      zeroApplicantRefunded:
          json['zero_applicant_refunded'] == 1 ||
          json['zero_applicant_refunded'] == true,
      jobType: (json['job_type'] ?? 'short').toString(),
      isAlwaysOpen:
          json['is_always_open'] == 1 || json['is_always_open'] == true,
      workDaysPerWeek:
          json['work_days_per_week'] != null
              ? int.tryParse(json['work_days_per_week'].toString())
              : null,
      requiredCerts: json['required_certs']?.toString(),
      welfare: json['welfare']?.toString(),
      locationDetail:
          (json['location_detail']?.toString().trim().isEmpty ?? true)
              ? null
              : json['location_detail'].toString().trim(),
      headcount: int.tryParse('${json['headcount'] ?? ''}'),
      postingDays: postingDays,
      headcountPerDay: int.tryParse('${json['headcount_per_day'] ?? ''}'),
      hiringDays: parseHiringDays(json['hiring_days']),
      breakMinutes: int.tryParse('${json['break_minutes'] ?? ''}'),
      unansweredCount: int.tryParse('${json['unanswered_count'] ?? ''}') ?? 0,
    );
  }
  // Job 클래스 안에 추가 (toJson 위에)
  /// 대표 좌표 + 추가 근무지 전부. 좌표 없는 건 뺀다.
  List<JobLocation> get geoPoints => [
    if (lat != 0.0 && lng != 0.0)
      JobLocation(
        address: location,
        locationCity: locationCity,
        lat: lat,
        lng: lng,
      ),
    ...locations.where((l) => l.hasGeo),
  ];

  /// 가장 가까운 근무지. 좌표가 하나도 없으면 null.
  JobLocation? nearestFrom(double fromLat, double fromLng) {
    JobLocation? best;
    double bestD = double.infinity;
    for (final p in geoPoints) {
      final d = haversineKm(fromLat, fromLng, p.lat, p.lng);
      if (d < bestD) {
        bestD = d;
        best = p;
      }
    }
    return best;
  }

  /// 근무지 중 가장 가까운 거리(km). 좌표가 하나도 없으면 null.
  double? distanceKmFrom(double fromLat, double fromLng) {
    final nearest = nearestFrom(fromLat, fromLng);
    if (nearest == null) return null;
    return haversineKm(fromLat, fromLng, nearest.lat, nearest.lng);
  }

  /// 목록 거리 필터. 근무지가 여러 곳이면 하나만 반경 안에 있어도 통과다.
  ///
  /// 전국 공고와 좌표 없는 공고는 거르지 않는다 — 여기서 버리면 사장님이
  /// 올린 공고가 아무에게도 안 보인다.
  bool withinRadiusKm(double fromLat, double fromLng, double radiusKm) {
    if (isNationwide) return true;
    final d = distanceKmFrom(fromLat, fromLng);
    if (d == null) return true;
    return d <= radiusKm;
  }

  /// 근무지 지역 라벨. 여러 곳이면 '고양 · 수원 · 제주'.
  String get regionLabel {
    if (isNationwide) return '전국';
    final cities = <String>[];
    for (final c in [
      locationCity,
      ...locations.map((l) => l.locationCity ?? ''),
    ]) {
      final v = c.trim();
      if (v.isNotEmpty && !cities.contains(v)) cities.add(v);
    }
    if (cities.isEmpty) return locationCity;
    return cities.join(' · ');
  }

  Job copyWith({double? matchScore, List<String>? matchReasons}) {
    return Job(
      id: id,
      userNumber: userNumber,
      title: title,
      location: location,
      locationCity: locationCity,
      pay: pay,
      payType: payType,
      startTime: startTime,
      endTime: endTime,
      isTimeNegotiable: isTimeNegotiable,
      category: category,
      description: description,
      company: company,
      applicantCount: applicantCount,
      viewCount: viewCount,
      createdAt: createdAt,
      appliedAt: appliedAt,
      startDate: startDate,
      endDate: endDate,
      publishAt: publishAt,
      pinnedUntil: pinnedUntil,
      premiumUntil: premiumUntil,
      expiresAt: expiresAt,
      weekdays: weekdays,
      lat: lat,
      lng: lng,
      locations: locations,
      isNationwide: isNationwide,
      imageUrls: imageUrls,
      status: status,
      chatRoomId: chatRoomId,
      clientId: clientId,
      workerId: workerId,
      isSameDayPay: isSameDayPay,
      isCertifiedCompany: isCertifiedCompany,
      isPaid: isPaid,
      aiReplyOn: aiReplyOn,
      isUrgent: isUrgent,
      isAgency: isAgency,
      agencyPhone: agencyPhone,
      allowPhoneApply: allowPhoneApply,
      agencyEmail: agencyEmail,
      agencyNote: agencyNote,
      externalApplyEnabled: externalApplyEnabled,
      externalApplyUrl: externalApplyUrl,
      externalApplyLabel: externalApplyLabel,
      matchScore: matchScore ?? this.matchScore,
      matchReasons: matchReasons ?? this.matchReasons,
      zeroApplicantRefunded: zeroApplicantRefunded,
      locationDetail: locationDetail,
      headcount: headcount,
      postingDays: postingDays,
      headcountPerDay: headcountPerDay,
      hiringDays: hiringDays,
      breakMinutes: breakMinutes,
      unansweredCount: unansweredCount,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'user_number': userNumber,
      'location': location,
      'location_city': locationCity,
      'pay': pay,
      'pay_type': payType,
      'start_time': startTime,
      'end_time': endTime,
      'is_time_negotiable': isTimeNegotiable ? 1 : 0,
      'category': category,
      'description': description,
      'company': company,
      // ✅ 항상 UTC ISO 저장
      'created_at': createdAt?.toUtc().toIso8601String(),
      'applied_at': appliedAt?.toUtc().toIso8601String(),
      'start_date': startDate?.toUtc().toIso8601String(),
      'end_date': endDate?.toUtc().toIso8601String(),
      'publish_at': publishAt?.toUtc().toIso8601String(),
      'pinned_until': pinnedUntil?.toUtc().toIso8601String(),
      'premium_until': premiumUntil?.toUtc().toIso8601String(),
      'expires_at': expiresAt?.toUtc().toIso8601String(),
      'weekdays': weekdays,
      'lat': lat,
      'lng': lng,
      'locations': locations.map((l) => l.toJson()).toList(),
      'is_nationwide': isNationwide ? 1 : 0,
      'image_urls': imageUrls,
      'status': status,
      'chat_room_id': chatRoomId,
      'client_id': clientId,
      'worker_id': workerId,
      'is_same_day_pay': isSameDayPay,
      'is_certified_company': isCertifiedCompany ? 1 : 0,
      'is_paid': isPaid ? 1 : 0,
      'is_agency': isAgency ? 1 : 0,
      'agency_phone': agencyPhone,
      'allow_phone_apply': allowPhoneApply ? 1 : 0,
      'agency_email': agencyEmail,
      'agency_note': agencyNote,
      'external_apply_enabled': externalApplyEnabled ? 1 : 0,
      'external_apply_url': externalApplyUrl,
      'external_apply_label': externalApplyLabel,
      'score': matchScore,
      'reasons': matchReasons,
      'zero_applicant_refunded': zeroApplicantRefunded ? 1 : 0,
      'location_detail': locationDetail,
      'headcount': headcount,
      if (postingDays != null) ...postingDays!.toJson(),
      'headcount_per_day': headcountPerDay,
      'break_minutes': breakMinutes,
    };
  }
}

bool _phoneCallOn(dynamic raw) {
  try {
    final m = raw is String ? jsonDecode(raw) : raw;
    return m is Map && m['call'] == true;
  } catch (_) {
    return false;
  }
}

bool _aiReplyOn(dynamic raw) {
  try {
    final m = raw is String ? jsonDecode(raw) : raw;
    return m is Map && m['enabled'] == true;
  } catch (_) {
    return false;
  }
}
