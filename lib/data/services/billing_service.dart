// 이용권·구독 한눈에 보기 — 게시 시트와 '내 이용권·구독' 화면이 같이 쓴다(가격 V4, 12-05).
// 서버 GET /api/billing/summary 한 번으로 받는다. 조회 실패 시 기존 혜택만 별도로 확인한다.
// 판매 금액은 계정마다 다를 수 있어 다른 응답이나 정가로 대신하지 않는다.
import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/constants.dart';
import 'authenticated_http_client.dart';
import 'job_service.dart';

String wonLabel(int n) => '${NumberFormat('#,###').format(n)}원';

class PlanProduct {
  const PlanProduct({
    required this.id,
    required this.kind,
    required this.name,
    required this.amount,
    this.plan,
    this.iosProductId,
    this.portoneProductId,
    this.phoneTerms,
    this.phoneDetail,
    this.aiTerms,
    this.offerLabel,
  });

  final String id;

  /// 'pass' | 'subscription'
  final String kind;
  final String name;
  final int amount;

  /// 구독만: 'many' | 'fast'
  final String? plan;
  final String? iosProductId;
  final String? portoneProductId;
  final String? phoneTerms;
  final String? phoneDetail;
  final String? aiTerms;

  /// 할인 중일 때만 서버가 준다('추천인 첫 결제 반값 · 정가 8,900원')
  final String? offerLabel;

  bool get isSubscription => kind == 'subscription';

  static PlanProduct? fromJson(Object? raw, String kind) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString();
    final amount = raw['amount'];
    if (id == null || id.isEmpty || amount is! num || !amount.isFinite ||
        amount <= 0 || amount != amount.toInt()) {
      return null;
    }
    final plan = raw['plan']?.toString();
    return PlanProduct(
      id: id,
      kind: kind,
      name: raw['name']?.toString() ?? (kind == 'pass' ? '바로 공개' : planName(plan)),
      amount: amount.toInt(),
      plan: plan,
      iosProductId:
          raw['iosProductId']?.toString() ??
          (kind == 'pass' ? null : iosSubscriptionIdByPlan[plan]),
      portoneProductId: raw['portoneProductId']?.toString() ?? id,
      phoneTerms: raw['phoneTerms']?.toString(),
      phoneDetail: raw['phoneDetail']?.toString(),
      aiTerms: raw['aiTerms']?.toString(),
      offerLabel: raw['offerLabel']?.toString(),
    );
  }
}

/// iOS는 기존 App Store 구독 상품을 다시 쓴다(계약 변경 2, 12-05 대표) — 서버 forSale 이 안 줄 때만 쓰는 값
const iosSubscriptionIdByPlan = {
  'many': 'kr.co.iljujob.sub.lite', // 많이 올리는 사장님 9,900원
  'fast': 'kr.co.iljujob.sub.pro', // 급하게 구하는 사장님 39,900원
};

String planName(String? plan) => switch (plan?.toLowerCase()) {
  'many' => '많이 올리는 사장님',
  'fast' => '급하게 구하는 사장님',
  'lite' => '베이직',
  'standard' => '스탠다드',
  'pro' => '무제한',
  _ => '구독',
};

class BillingSubscription {
  const BillingSubscription({
    required this.plan,
    this.version,
    required this.name,
    this.periodEnd,
    this.canceled = false,
    this.provider,
    this.unlimitedFree = false,
    this.unlimitedInstant = false,
  });

  final String? plan;
  final String? version;
  final String name;
  final DateTime? periodEnd;
  final bool canceled;

  /// 'app_store' | 'portone' | 'web' | 'admin' (옛 서버면 null)
  final String? provider;
  final bool unlimitedFree;
  final bool unlimitedInstant;
}

class BillingSummary {
  const BillingSummary({
    this.phoneOffer,
    this.instantPasses = 0,
    this.instant7Passes = 0,
    this.urgentPasses = 0,
    this.subscription,
    this.freeUsed,
    this.freeLimit,
    this.instantPaidThisMonth = 0,
    this.forSale = const [],
    this.balanceKnown = true,
    this.subscriptionKnown = true,
    this.fromLegacy = false,
  });

  final String? phoneOffer;
  final int instantPasses;

  /// 옛 바로 공개 7일권(판매 끝, 가진 것만 쓴다)
  final int instant7Passes;

  /// 옛 긴급 호출 이용권 — 판매는 끝났고 가진 것만 쓴다
  final int urgentPasses;
  final BillingSubscription? subscription;

  /// null = 모름(막지 않고 서버에 맡긴다). limit -1 = 무제한
  final int? freeUsed;
  final int? freeLimit;

  /// 이번 달(KST) 바로 공개 유료 결제 횟수 — '단건이면 44,500원' 비교 줄 판단
  final int instantPaidThisMonth;
  final List<PlanProduct> forSale;
  final bool balanceKnown;
  final bool subscriptionKnown;
  final bool fromLegacy;

  bool get freeUnlimited =>
      freeLimit == -1 || (subscription?.unlimitedFree ?? false);
  bool get freeExhausted =>
      !freeUnlimited &&
      freeLimit != null &&
      freeUsed != null &&
      freeUsed! >= freeLimit!;

  /// 추천인 가격은 계정별로 다르다. 단건 상품이 하나로 확정될 때만 구매할 수 있다.
  PlanProduct? get pass {
    if (fromLegacy) return null;
    final single = forSale.where((p) => p.kind == 'pass' && p.id == 'instant_1');
    return single.length == 1 && single.first.amount > 0 ? single.first : null;
  }

  /// 지금 이 구독을 살 수 있나 — 구독이 없거나, 안드로이드(PortOne 30일)에서 같은 구독을 30일 늘릴 때만
  bool canBuySubscription(String plan, {required bool isIos}) =>
      subscription == null || (!isIos && subscription!.plan == plan);

  /// 안드로이드 같은 구독 다시 사기 = 지금 끝나는 날에서 30일 연장
  bool isExtension(String plan, {required bool isIos}) =>
      subscription != null && !isIos && subscription!.plan == plan;

  PlanProduct? subscriptionFor(String plan) =>
      forSale.where((p) => p.isSubscription && p.plan == plan).firstOrNull;

  /// '단건이면 44,500원' — 이번 달 바로 공개를 4번 이상 결제한 사장님에게만(대표 12-05)
  String? get fastCompareLine {
    final product = pass;
    return instantPaidThisMonth >= 4 && product != null ? '단건이면 ${wonLabel(product.amount * 5)}' : null;
  }

  static BillingSummary fromJson(Map<String, dynamic> j) {
    final passes = j['passes'] is Map ? j['passes'] as Map : const {};
    final sub = j['subscription'];
    final free = j['free'] is Map ? j['free'] as Map : const {};
    final sale = j['ok'] != false && j['forSale'] is Map ? j['forSale'] as Map : const {};
    List<PlanProduct> list(Object? raw, String kind) =>
        raw is List
            ? raw
                .map((e) => PlanProduct.fromJson(e, kind))
                .whereType<PlanProduct>()
                .toList()
            : const [];
    final forSale = [
      ...list(sale['passes'], 'pass'),
      ...list(sale['subscriptions'], 'subscription'),
    ];
    int? toInt(Object? v) => v is num ? v.toInt() : int.tryParse('$v');
    return BillingSummary(
      phoneOffer: const ['v1_a', 'v1_b'].contains(j['phoneOffer']) ? j['phoneOffer'] as String : null,
      instantPasses: toInt(passes['instant']) ?? 0,
      instant7Passes: toInt(passes['instant7']) ?? 0,
      urgentPasses: toInt(passes['urgent']) ?? 0,
      subscription:
          sub is Map
              ? BillingSubscription(
                plan: sub['plan']?.toString(),
                version: sub['version']?.toString(),
                name: sub['name']?.toString() ?? planName(sub['plan']?.toString()),
                periodEnd: DateTime.tryParse('${sub['periodEnd']}'),
                canceled: sub['canceled'] == true,
                provider: sub['provider']?.toString(),
                unlimitedFree: sub['unlimitedFree'] == true,
                unlimitedInstant: sub['unlimitedInstant'] == true,
              )
              : null,
      freeUsed: toInt(free['used']),
      freeLimit: toInt(free['limit']),
      instantPaidThisMonth: toInt(j['instantPaidThisMonth']) ?? 0,
      forSale: forSale,
      balanceKnown: toInt(passes['instant']) != null,
      subscriptionKnown: j.containsKey('subscription') && (sub == null || sub is Map),
    );
  }
}

class BillingService {
  const BillingService._();

  /// 결제 화면 '최근 결제' 한 줄(12-06 대표 결정). 내역은 지급까지 끝난 결제만 담긴다. 없거나 실패하면 null(줄을 안 보임)
  static Future<({String name, String value})?> fetchLastPayment() async {
    try {
      final res = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/pass/history'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final items = (jsonDecode(res.body) as Map)['items'] as List?;
      return items == null || items.isEmpty ? null : lastPaymentLine(items.first as Map);
    } catch (_) {
      return null;
    }
  }

  /// {at, name, amount} → ('바로 공개 1개', '12/6 · 8,900원')
  static ({String name, String value})? lastPaymentLine(Map item) {
    final at = DateTime.tryParse('${item['at']}')?.toLocal();
    final amount = (item['amount'] as num?)?.toInt();
    if (at == null || amount == null) return null;
    return (
      name: '${item['name'] ?? '결제'}',
      value: '${at.month}/${at.day} · ${NumberFormat('#,###').format(amount)}원',
    );
  }

  static Future<BillingSummary> fetchSummary() async {
    try {
      final res = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/billing/summary'),
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final d = jsonDecode(utf8.decode(res.bodyBytes));
        if (d is Map<String, dynamic> && d['ok'] != false) {
          return BillingSummary.fromJson(d);
        }
      }
    } catch (_) {}
    return _fetchLegacy();
  }

  // ponytail: 서버 /api/billing/summary 가 퍼진 뒤 지운다
  static Future<BillingSummary> _fetchLegacy() async {
    final prefs = await SharedPreferences.getInstance();
    final clientId = prefs.getInt('userId') ?? 0;
    Future<Map?> getJson(String path) async {
      try {
        final r = await AuthenticatedHttpClient.get(
          Uri.parse('$baseUrl$path'),
        ).timeout(const Duration(seconds: 6));
        if (r.statusCode != 200) return null;
        final d = jsonDecode(utf8.decode(r.bodyBytes));
        return d is Map ? d : null;
      } catch (_) {
        return null;
      }
    }

    final results = await Future.wait([
      getJson('/api/pass/remain?clientId=$clientId'),
      getJson('/api/subscription/status'),
    ]);
    final quota = await JobService.fetchFreeQuota();
    final remain = results[0] ?? const {};
    final s = results[1];
    final plan = s?['plan']?.toString().toLowerCase();
    return BillingSummary(
      instantPasses:
          int.tryParse('${remain['instant'] ?? remain['remaining'] ?? 0}') ?? 0,
      instant7Passes: int.tryParse('${remain['instant7'] ?? 0}') ?? 0,
      urgentPasses: int.tryParse('${remain['urgent'] ?? 0}') ?? 0,
      subscription:
          s?['active'] == true
              ? BillingSubscription(
                plan: plan,
                version: s?['entitlementVersion']?.toString(),
                name: planName(plan),
                periodEnd: DateTime.tryParse('${s?['expiresAt']}'),
                canceled: s?['canceled'] == true,
                unlimitedFree: plan == 'many',
                unlimitedInstant: plan == 'pro' || plan == 'fast',
              )
              : null,
      freeUsed: quota?.used,
      freeLimit: quota?.limit,
      balanceKnown: int.tryParse('${remain['instant'] ?? remain['remaining']}') != null,
      subscriptionKnown: s?['active'] is bool,
      fromLegacy: true,
    );
  }
}

// ── 게시 시트 상태(시안 1a·1b·2a·2b) ─────────────────────────────

/// 근무가 이틀 안인지 — 바로 공개를 미리 고르는 기준
bool workWithinTwoDays(DateTime? workStartKst, DateTime nowKst) =>
    workStartKst != null &&
    workStartKst.difference(nowKst) <= const Duration(hours: 48);

/// '오늘'·'내일'·'모레' — 추천 뱃지 글자
String workDayWord(DateTime workStartKst, DateTime nowKst) {
  final days = DateTime.utc(workStartKst.year, workStartKst.month, workStartKst.day)
      .difference(DateTime.utc(nowKst.year, nowKst.month, nowKst.day))
      .inDays;
  return days <= 0 ? '오늘' : days == 1 ? '내일' : '모레';
}

/// '40분'·'2시간'·'1시간 30분'·'2일'
String durationWords(Duration d) {
  if (d.inHours >= 24) return '${d.inDays}일';
  final h = d.inHours, m = d.inMinutes % 60;
  if (h == 0) return '$m분';
  return m == 0 ? '$h시간' : '$h시간 $m분';
}

/// 1a 무료 남음 · 1b 이용권/구독으로 바로 공개 가능 · 2a 무료 다 씀 · 2b 무료 다 씀 + 근무 이틀 안
String publishSheetState({
  required bool freeExhausted,
  required bool canInstantWithoutPay,
  required bool workSoon,
}) {
  if (freeExhausted) return workSoon ? '2b' : '2a';
  return canInstantWithoutPay ? '1b' : '1a';
}

/// 이용권이 없을 때는 유료 결제를 미리 고르지 않는다.
String? publishDefaultChoice({
  required bool allowFree,
  required bool canInstantWithoutPay,
  String? initialChoice,
}) {
  if (canInstantWithoutPay && !(allowFree && initialChoice == 'free')) return 'instant';
  return allowFree ? 'free' : null;
}
