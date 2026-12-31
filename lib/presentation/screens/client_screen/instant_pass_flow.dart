// ignore_for_file: use_build_context_synchronously  (_toast·_done이 mounted를 직접 확인한다)
// 바로 공개 이용권으로 '지금 공개'(예약 공고) · '맨 위로 올리기'(공개 중 공고) — 결제→적용을 한 곳에서.
// 홈·지원자 탭·지원 0명 시트·등록 완료 시트가 모두 runInstantPass 하나만 부른다.
// 산 뒤에는 공고를 다시 읽어 지금 상태에 맞는 쪽(지금 공개/맨 위로)으로 적용한다 — 결제 중 예약 공고가 공개돼도 안 어긋난다.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/config/constants.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/data/services/ai_api.dart';
import 'package:iljujob/data/services/authenticated_http_client.dart';
import 'package:iljujob/data/services/billing_service.dart';
import 'package:iljujob/data/services/client_tracking_service.dart';
import 'package:iljujob/data/services/commerce_catalog_service.dart';
import 'package:iljujob/data/services/job_service.dart';
import 'package:iljujob/presentation/screens/client_screen/client_home_screen.dart'
    show isJobPinned, isJobReserved;
import 'package:iljujob/presentation/screens/plan_hub_screen.dart';
import 'package:iljujob/presentation/screens/plan_checkout.dart';
import 'package:iljujob/widget/app_ui.dart';

/// 무료 예약 후 지급된 이용권과 추천인 혜택을 다시 읽는다. 결제는 시작하지 않는다.
Future<String?> instantOfferLabel() async {
  final summary = await BillingService.fetchSummary();
  if (summary.fromLegacy) return null;
  if (summary.instantPasses == -1 || (summary.subscription?.unlimitedInstant ?? false)) {
    return '구독 혜택';
  }
  if (summary.instantPasses > 0) return '이용권 1장 사용';
  if (!summary.hasInstantPrice) return null;
  final pass = summary.forSale.firstWhere((p) => p.id == 'instant_1');
  final checkout = PlanCheckout(source: 'instant_offer');
  await checkout.loadStorePrices([pass]);
  return checkout.confirmedPrice(pass);
}

/// 이용권 환급 문구는 앱 어디서나 이 한 줄.
/// 바로 공개 고정이 닿는 범위(서버 lib/pinScope와 같은 뜻) — 돈·이용권을 쓰기 직전 화면이 같이 쓴다
const kPinScopeLine = '알바생이 고른 거리·조건에 맞으면 20km 안에서 최대 3일 위쪽 노출 · 한 업체는 가까운 5개까지';

const kPassRefundLine = '공고가 끝날 때까지 지원·채팅이 한 번도 없으면 이용권으로 돌려 드려요';

enum InstantAction { publishNow, raise }

bool _isOpen(Job j) =>
    j.status != 'closed' &&
    (j.expiresAt == null ||
        j.expiresAt!.toUtc().isAfter(DateTime.now().toUtc()));

/// 지금 이 공고에 쓸 수 있는 일. 예약 → 지금 공개, 공개 중·미고정·순위를 알고 1위 아님 → 맨 위로, 그 밖은 null.
/// 순위를 모르면 맨 위로 올리기는 권하지 않는다.
InstantAction? pickInstantAction(Job job, {int? rank}) {
  if (!_isOpen(job)) return null;
  if (isJobReserved(job)) return InstantAction.publishNow;
  if (isJobPinned(job) || rank == null || rank == 1) return null;
  return InstantAction.raise;
}

String _idleMessage(Job job, int? rank) {
  if (!_isOpen(job)) return '이미 마감된 공고예요';
  if (isJobPinned(job)) return '이미 맨 위에 고정된 공고예요';
  if (rank == 1) return '이미 맨 위쪽에 보이는 공고예요';
  if (rank == null) return '순위를 확인하지 못했어요. 잠시 뒤 다시 눌러 주세요';
  return '지금은 쓸 수 없는 공고예요';
}

void _toast(BuildContext c, String msg) {
  if (!c.mounted) return;
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

/// 테스트에서 바꿔 끼우는 바깥 일들(서버 호출·결제 화면·확인 시트). 기본값이 실제 동작이다.
class InstantPassDeps {
  const InstantPassDeps({
    this.fetchJob = _fetchJob,
    this.apply = _apply,
    this.fetchBalance = _fetchBalance,
    this.openPurchase = _openPurchase,
    this.confirm = _confirm,
    this.fetchRank = fetchJobRank,
    this.isUnlimited = _fetchIsUnlimited,
  });

  /// 내 공고의 지금 근처 순위(홈과 같은 노출 API). 모르면 null
  final Future<int?> Function(int jobId) fetchRank;

  /// 무제한 구독(plan pro/fast)인가 — 맞으면 구매 화면 없이 구독 혜택으로 올린다. 모르면 false
  final Future<bool> Function() isUnlimited;

  final Future<Job> Function(String jobId) fetchJob;

  /// 적용 API 결과 상태 코드(200 성공 · 402 이용권 없음 · 409 이미 적용 · 0 통신 오류)
  final Future<int> Function(
    InstantAction action,
    int jobId,
    String passType,
    bool paidJob,
  )
  apply;

  /// 가진 바로 공개 이용권 장수(-1 무제한). 모르면 null
  final Future<int?> Function() fetchBalance;
  final Future<bool?> Function(BuildContext context, String source)
  openPurchase;

  /// 적용 전 확인. 쓸 passType('instant'/'instant_7d')을 돌려주고, 취소면 null
  final Future<String?> Function(
    BuildContext context,
    InstantAction action,
    Job job,
  )
  confirm;
}

/// 순위는 30km 안 활동 알바생 목록들의 중간값(추정)이라 '몇 번째'라고 단정하지 않는다
String aboutRank(int rank) => rank == 1 ? '맨 위쪽' : '약 $rank번째';

/// 내 공고의 지금 근처 순위 — 홈 '내 공고 노출'과 같은 API. 모르면 null.
Future<int?> fetchJobRank(int jobId) async {
  try {
    final res = await AuthenticatedHttpClient.get(
      Uri.parse('$baseUrl/api/job/my-exposure'),
    );
    if (res.statusCode != 200) return null;
    for (final m in (jsonDecode(res.body)['items'] as List? ?? const []).whereType<Map>()) {
      if ((m['jobId'] as num?)?.toInt() == jobId) return (m['rank'] as num?)?.toInt();
    }
  } catch (_) {}
  return null;
}

bool _unlimitedOf(SubscriptionStatus sub) =>
    sub.active &&
    (sub.plan == 'fast' ||
        (sub.plan == 'pro' &&
            (sub.entitlementVersion == 'v3' ||
                sub.entitlementVersion == null ||
                sub.entitlementVersion == 'legacy_v1')));

Future<bool> _fetchIsUnlimited() async {
  try {
    return _unlimitedOf(await AiApi(baseUrl).fetchMySubscription());
  } catch (_) {
    return false;
  }
}

Future<Job> _fetchJob(String id) => JobService.fetchJobById(id);

Future<int> _apply(
  InstantAction action,
  int jobId,
  String passType,
  bool paidJob,
) async {
  try {
    if (action == InstantAction.publishNow) {
      // 유료로 올린 예약 공고는 이용권 없이 공개된다
      await JobService.publishNow(
        jobId,
        passType: paidJob ? 'instant' : passType,
      );
      return 200;
    }
    return (await AuthenticatedHttpClient.postJson(
      Uri.parse('$baseUrl/api/job/$jobId/raise-instant'),
    )).statusCode;
  } on NoPassException {
    return 402;
  } catch (e) {
    // publishNow는 200이 아니면 'HTTP 코드: 본문' 예외 — 코드가 없으면 통신 오류(0)
    final m = RegExp(r'HTTP (\d{3})').firstMatch(e.toString());
    return m == null ? 0 : int.parse(m.group(1)!);
  }
}

Future<int?> _fetchBalance() async {
  try {
    final r = await AuthenticatedHttpClient.get(
      Uri.parse('$baseUrl/api/pass/remain'),
    );
    if (r.statusCode != 200) return null;
    return (jsonDecode(r.body)['instant'] as num?)?.toInt();
  } catch (_) {
    return null;
  }
}

Future<bool?> _openPurchase(BuildContext context, String source) =>
    Navigator.push<bool>(
      context,
      // 지금 공개·맨 위로 올리기는 구독이 아니라 이용권만 쓴다 — 구독은 팔지 않는다
      MaterialPageRoute(
        builder:
            (_) => PlanHubScreen(
              source: source,
              initialPick: 'pass',
              popOnSuccess: true,
              passOnly: true,
            ),
      ),
    );

Future<String?> _confirm(
  BuildContext context,
  InstantAction action,
  Job job,
) async {
  if (action == InstantAction.publishNow) {
    if (job.isPaid) return 'instant'; // 유료 예약 공고는 이용권 없이 공개
    return _confirmPublishNow(context, job);
  }
  final unlimited = await _fetchIsUnlimited();
  if (!context.mounted) return null;
  final ok = await showAppSheet(
    context,
    title: '맨 위로 올릴까요?',
    message:
        '「${job.title}」\n$kPinScopeLine\n근무일까지 최대 7일 노출돼요.${unlimited ? '' : '\n$kPassRefundLine'}',
    child: Text(
      unlimited ? '구독 혜택으로 올려요' : '바로 공개 이용권 1장을 써요',
      style: AppTextStyles.body2.copyWith(color: AppColors.textTertiary),
    ),
    cancelLabel: '취소',
    confirmLabel: '맨 위로 올리기',
  );
  return ok ? 'instant' : null;
}

// 적용된 뒤의 공고 모습: 예약이 풀렸거나(지금 공개) 맨 위 고정이 붙었으면(맨 위로) 이미 된 것
bool _alreadyApplied(InstantAction action, Job again) =>
    action == InstantAction.publishNow
        ? !isJobReserved(again)
        : isJobPinned(again);

/// 성공하면 true. 이용권이 없으면 결제 화면(바로 공개 1회만)을 거쳐 산 뒤 공고를 다시 읽어 적용한다.
Future<bool> runInstantPass(
  BuildContext context,
  Job job, {
  required String source,
  int? rank,
  int? expectedOwner,
  InstantPassDeps deps = const InstantPassDeps(),
}) async {
  final jobId = int.tryParse(job.id.toString());
  if (jobId == null) return false;
  final first = pickInstantAction(job, rank: rank);
  ClientTrackingService.instance.track(
    'instant_flow_start',
    properties: {
      'job_id': job.id,
      'source': source,
      'action': first?.name ?? 'none',
    },
  );

  // ② 눌렀을 때의 공고를 다시 읽는다(목록 값은 낡았을 수 있다)
  final Job fresh;
  try {
    fresh = await deps.fetchJob(job.id.toString());
  } catch (_) {
    if (context.mounted) _toast(context, '공고를 불러오지 못했어요. 인터넷 연결을 확인해 주세요.');
    return false;
  }
  if (!context.mounted) return false;
  if (expectedOwner != null &&
      (fresh.clientId != expectedOwner || fresh.id.toString() != job.id.toString() ||
          !const {'active', 'reserved'}.contains(fresh.status))) {
    _toast(context, '현재 모집 중인 내 공고인지 확인해 주세요.');
    return false;
  }
  // 순위는 누른 순간 다시 읽는다(목록 값은 낡았을 수 있다). 읽지 못하면 옛 값을 쓰지 않고 맨 위로 올리지 않는다
  rank = await deps.fetchRank(jobId);
  if (!context.mounted) return false;
  final action = pickInstantAction(fresh, rank: rank);
  if (action == null) {
    _toast(context, _idleMessage(fresh, rank));
    return false;
  }
  final unlimited = action == InstantAction.raise && await deps.isUnlimited();
  if (!context.mounted) return false;
  // 다른 화면의 유료 예약은 즉시 공개된다. 아리의 ‘확인하기’는 무료여도 한 번 더 묻는다.
  if (expectedOwner != null && action == InstantAction.publishNow && fresh.isPaid) {
    final agreed = await showAppSheet(
      context,
      title: '지금 공개할까요?',
      message: '「${fresh.title}」 공고를 추가 이용권 없이 지금 공개해요.',
      cancelLabel: '취소',
      confirmLabel: '지금 공개',
    );
    if (!agreed || !context.mounted) return false;
  }
  final passType = await deps.confirm(context, action, fresh);
  if (passType == null || !context.mounted) return false;

  final code = await deps.apply(action, jobId, passType, fresh.isPaid);
  if (code == 200) return _done(context, job, source, action);
  if (code == 402 && unlimited) {
    // 구독 혜택으로 올리는 사람은 구매 화면으로 보내지 않는다
    _toast(context, '구독 혜택을 확인하지 못했어요. 잠시 뒤 다시 시도해 주세요.');
    return false;
  }
  if (code == 402) {
    final bought = await deps.openPurchase(context, source);
    if (bought != true || !context.mounted) return false;
    // 결제 화면은 산 뒤에야 닫힌다 — 이미 낸 돈이니 여기서부터는 구매 화면으로 다시 가지 않는다
    return _applyOwnedPass(context, job, source, rank, deps);
  }
  return _explainFailure(
    context,
    job,
    source,
    action,
    code,
    deps,
    rank: rank,
    afterPurchase: false,
  );
}

/// 산 이용권(또는 지금 가진 이용권)을 같은 공고에 쓴다. 공고를 다시 읽어 지금 상태에 맞는 쪽으로 적용한다.
Future<bool> _applyOwnedPass(
  BuildContext context,
  Job job,
  String source,
  int? rank,
  InstantPassDeps deps,
) async {
  final jobId = int.parse(job.id.toString());
  var code = 0;
  InstantAction? action;
  try {
    final again = await deps.fetchJob(job.id.toString());
    // 결제하는 사이 순위가 바뀌었을 수 있다 — 적용 직전에 다시 읽는다. 이미 1위·고정이면 쓰지 않는다
    final nowRank = await deps.fetchRank(jobId);
    action = pickInstantAction(again, rank: nowRank);
    if (action == null && !isJobReserved(again) && _isOpen(again)) {
      if (!context.mounted) return false;
      _toast(
        context,
        nowRank == 1 || isJobPinned(again)
            ? '이미 맨 위쪽에 있어요. 이용권은 그대로 있어요'
            : '순위를 확인하지 못했어요. 잠시 뒤 다시 눌러 주세요. 이용권은 그대로 있어요',
      );
      return false;
    }
    if (action != null) {
      code = await deps.apply(action, jobId, 'instant', again.isPaid);
    }
    if (action == null) code = 409;
  } catch (_) {
    code = 0;
  }
  if (code == 200 && action != null) return _done(context, job, source, action);
  return _explainFailure(
    context,
    job,
    source,
    action,
    code,
    deps,
    rank: rank,
    afterPurchase: true,
  );
}

/// 적용이 안 됐을 때: 공고를 다시 읽어 사실 이미 됐으면 성공, 아니면 원인에 맞는 말.
Future<bool> _explainFailure(
  BuildContext context,
  Job job,
  String source,
  InstantAction? action,
  int code,
  InstantPassDeps deps, {
  int? rank,
  required bool afterPurchase,
}) async {
  Job? again;
  try {
    again = await deps.fetchJob(job.id.toString());
  } catch (_) {}
  if (action != null && again != null && _alreadyApplied(action, again)) {
    return _done(context, job, source, action);
  }
  if (afterPurchase || code != 402) {
    ClientTrackingService.instance.track(
      'instant_flow_failed',
      properties: {'job_id': job.id, 'source': source, 'code': code},
    );
  }
  final String why = switch (code) {
    0 => '연결이 불안정해요. 다시 시도해 주세요.',
    409 => '이미 공개된 공고예요.',
    402 => '이용권을 확인하지 못했어요. 잠시 뒤 다시 시도해 주세요.',
    _ => '바로 쓰지 못했어요. 다시 시도해 주세요.',
  };
  if (!afterPurchase) {
    if (context.mounted) _toast(context, why);
    return false;
  }
  // 산 뒤 실패 — 잔액을 확인한 뒤에만 '남아 있다'고 말한다
  final balance = await deps.fetchBalance();
  if (!context.mounted) return false;
  if (balance == null || balance == 0) {
    _toast(context, why);
    return false;
  }
  final retry = await showAppSheet(
    context,
    title: code == 402 ? '이용권 확인이 늦어지고 있어요' : '이용권 1장은 그대로 남아 있어요',
    message: switch (code) {
      0 => why,
      402 => '이용권 확인이 늦어지고 있어요. 잠시 뒤 다시 시도해 주세요. 이용권은 그대로 있어요.',
      409 => '공고 상태가 바뀌었어요.',
      _ => '잠시 뒤 다시 시도해 주세요. 이용권은 그대로 있어요.',
    },
    cancelLabel: '나중에 쓸게요',
    confirmLabel: '이 공고에 쓰기',
  );
  if (retry && context.mounted) {
    return _applyOwnedPass(context, job, source, rank, deps);
  }
  return false;
}

bool _done(BuildContext context, Job job, String source, InstantAction action) {
  ClientTrackingService.instance.track(
    'instant_flow_applied',
    properties: {'job_id': job.id, 'source': source, 'action': action.name},
  );
  if (context.mounted) {
    _toast(
      context,
      action == InstantAction.publishNow
          ? '지금 공개했어요'
          : '맨 위로 올렸어요. 최대 3일 동안 위쪽에 보여요.',
    );
  }
  return true;
}

/// 무료 예약 공고 '지금 공개' 확인 시트. 구독 혜택·이용권·7일권 중 쓸 것을 돌려준다(취소하면 null).
Future<String?> _confirmPublishNow(BuildContext context, Job job) async {
  // v3는 결제기간 제공량, 구버전은 기존 지급 이용권을 따로 사용한다.
  final SubscriptionStatus sub;
  try {
    sub = await AiApi(baseUrl).fetchMySubscription();
  } catch (_) {
    if (context.mounted) _toast(context, '이용권 정보를 불러오지 못했어요. 다시 시도해 주세요.');
    return null;
  }
  if (!context.mounted) return null;
  final isUnlimited = _unlimitedOf(sub);
  final v3Available =
      sub.active &&
      sub.entitlementVersion == 'v3' &&
      (sub.instantRemaining == -1 || (sub.instantRemaining ?? 0) > 0);
  var sevenDayAvailable = false;
  try {
    final catalog = await const CommerceCatalogService().fetchProducts();
    if (catalog.any((p) => p.id == 'instant7_1')) {
      final balance = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/pass/remain'),
      );
      if (balance.statusCode == 200) {
        sevenDayAvailable =
            (jsonDecode(balance.body)['instant7'] as num? ?? 0) > 0;
      }
    }
  } catch (_) {}
  if (!context.mounted) return null;

  // 7일권이 있을 때만 무엇을 쓸지 고르는 카드, 없으면 버튼만. 돌려주는 값은 서버 pass_type 그대로 'instant' / 'instant_7d'.
  var pick = 'instant';
  Widget passCard(String value, String label, StateSetter set) => AppSelectCard(
    selected: pick == value,
    onTap: () => set(() => pick = value),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(
            pick == value
                ? Icons.radio_button_checked_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 22,
            color: pick == value ? AppColors.primary : AppColors.textDisabled,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ),
  );
  final ok = await showAppSheet(
    context,
    title: '지금 공개할까요?',
    message: '「${job.title}」\n12시간 기다리지 않고 지금 바로 공개해요.\n$kPinScopeLine',
    cancelLabel: '취소',
    confirmLabel: '지금 공개',
    child:
        sevenDayAvailable
            ? StatefulBuilder(
              builder:
                  (_, set) => Column(
                    children: [
                      passCard(
                        'instant',
                        v3Available || isUnlimited
                            ? '구독 혜택으로 공개하기'
                            : '바로 공개 이용권 1장 쓰기',
                        set,
                      ),
                      const SizedBox(height: 8),
                      passCard('instant_7d', '보유한 7일권 1개 쓰기', set),
                    ],
                  ),
            )
            : Text(
              v3Available || isUnlimited ? '구독 혜택으로 공개해요' : '바로 공개 이용권 1장을 써요',
              style: AppTextStyles.body2.copyWith(
                color: AppColors.textTertiary,
              ),
            ),
  );
  return ok ? pick : null;
}
