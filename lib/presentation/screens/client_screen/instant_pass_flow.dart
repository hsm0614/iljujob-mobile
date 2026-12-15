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
import 'package:iljujob/data/services/client_tracking_service.dart';
import 'package:iljujob/data/services/commerce_catalog_service.dart';
import 'package:iljujob/data/services/job_service.dart';
import 'package:iljujob/presentation/screens/client_screen/client_home_screen.dart'
    show isJobPinned, isJobReserved;
import 'package:iljujob/presentation/screens/plan_hub_screen.dart';
import 'package:iljujob/widget/app_ui.dart';

/// 이용권 환급 문구는 앱 어디서나 이 한 줄.
const kPassRefundLine = '공고가 끝날 때까지 지원·채팅이 한 번도 없으면 이용권으로 돌려 드려요';

enum InstantAction { publishNow, raise }

bool _isOpen(Job j) =>
    j.status != 'closed' &&
    (j.expiresAt == null ||
        j.expiresAt!.toUtc().isAfter(DateTime.now().toUtc()));

/// 지금 이 공고에 쓸 수 있는 일. 예약 → 지금 공개, 공개 중·미고정·1위 아님 → 맨 위로, 그 밖은 null.
InstantAction? pickInstantAction(Job job, {int? rank}) {
  if (!_isOpen(job)) return null;
  if (isJobReserved(job)) return InstantAction.publishNow;
  if (isJobPinned(job) || rank == 1) return null;
  return InstantAction.raise;
}

String _idleMessage(Job job, int? rank) {
  if (!_isOpen(job)) return '이미 마감된 공고예요';
  if (isJobPinned(job)) return '이미 맨 위에 고정된 공고예요';
  if (rank == 1) return '이미 맨 위에 있는 공고예요';
  return '지금은 쓸 수 없는 공고예요';
}

void _toast(BuildContext c, String msg) {
  if (!c.mounted) return;
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

enum _Res { ok, noPass, failed }

/// 성공하면 true. 이용권이 없으면 결제 화면(바로 공개 1회만)을 거쳐 산 뒤 공고를 다시 읽어 적용한다.
Future<bool> runInstantPass(
  BuildContext context,
  Job job, {
  required String source,
  int? rank,
}) async {
  final jobId = int.tryParse(job.id.toString());
  if (jobId == null) return false;
  final tracker = ClientTrackingService.instance;
  final first = pickInstantAction(job, rank: rank);
  tracker.track(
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
    fresh = await JobService.fetchJobById(job.id.toString());
  } catch (_) {
    if (context.mounted) _toast(context, '공고를 불러오지 못했어요. 인터넷 연결을 확인해 주세요.');
    return false;
  }
  if (!context.mounted) return false;
  final action = pickInstantAction(fresh, rank: rank);
  if (action == null) {
    _toast(context, _idleMessage(fresh, rank));
    return false;
  }

  // 적용 전 확인(이미 결제를 마친 뒤 다시 적용할 때는 묻지 않는다)
  var passType = 'instant';
  if (action == InstantAction.publishNow && !fresh.isPaid) {
    final picked = await _confirmPublishNow(context);
    if (picked == null || !context.mounted) return false;
    passType = picked;
  } else if (action == InstantAction.raise) {
    final ok = await showAppSheet(
      context,
      title: '맨 위로 올릴까요?',
      message:
          '바로 공개 이용권 1장(8,900원)으로 30km 안 알바생 목록 맨 위에 최대 3일 · 근무일까지 최대 7일 노출돼요.\n$kPassRefundLine',
      cancelLabel: '취소',
      confirmLabel: '이용권 1장으로 올리기',
    );
    if (!ok || !context.mounted) return false;
  }

  var res = await _apply(action, jobId, passType, paidJob: fresh.isPaid);
  var applied = action;
  // ignore: use_build_context_synchronously
  if (res == _Res.ok) return _done(context, job, source, applied);

  if (res == _Res.noPass) {
    // 이용권이 없다 → 바로 공개 1회만 파는 화면. 구독은 맨 위로 올리기에 쓰이지 않아 팔지 않는다
    if (!context.mounted) return false;
    final bought = await Navigator.push<bool>(
      context,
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
    if (bought != true || !context.mounted) return false;

    // ③ 산 뒤 공고를 다시 읽어 지금 상태에 맞게 적용
    String code = 'reread';
    try {
      final again = await JobService.fetchJobById(job.id.toString());
      final next = pickInstantAction(again, rank: rank);
      if (next == null) {
        code = 'not_applicable';
      } else {
        applied = next;
        res = await _apply(next, jobId, 'instant', paidJob: again.isPaid);
        // ignore: use_build_context_synchronously
        if (res == _Res.ok) return _done(context, job, source, applied);
        code = res == _Res.noPass ? 'no_pass' : 'apply_failed';
      }
    } catch (_) {}
    // ⑤ 샀는데 못 썼다 — 이용권은 남아 있다
    tracker.track(
      'instant_flow_failed',
      properties: {'job_id': job.id, 'source': source, 'code': code},
    );
    if (!context.mounted) return false;
    final retry = await showAppSheet(
      context,
      title: '이용권 1장은 그대로 남아 있어요',
      message: '결제하는 동안 공고 상태가 바뀌어 바로 쓰지 못했어요.',
      cancelLabel: '나중에 쓸게요',
      confirmLabel: '이 공고에 쓰기',
    );
    if (retry && context.mounted) {
      return runInstantPass(context, job, source: source, rank: rank);
    }
    return false;
  }

  if (context.mounted) _toast(context, '바로 쓰지 못했어요. 다시 시도해 주세요.');
  return false;
}

/// 적용 성공 기록 + 토스트(화면이 이미 닫혔으면 토스트만 건너뛴다). 돈이 나간 일이라 항상 true.
bool _done(BuildContext context, Job job, String source, InstantAction action) {
  ClientTrackingService.instance.track(
    'instant_flow_applied',
    properties: {'job_id': job.id, 'source': source, 'action': action.name},
  );
  if (context.mounted) {
    // ignore: use_build_context_synchronously
    _toast(
      context,
      action == InstantAction.publishNow
          ? '지금 공개했어요'
          : '맨 위로 올렸어요. 3일 동안 위쪽에 보여요.',
    );
  }
  return true;
}

Future<_Res> _apply(
  InstantAction action,
  int jobId,
  String passType, {
  required bool paidJob,
}) async {
  try {
    if (action == InstantAction.publishNow) {
      // 유료로 올린 예약 공고는 이용권 없이 공개된다
      await JobService.publishNow(
        jobId,
        passType: paidJob ? 'instant' : passType,
      );
      return _Res.ok;
    }
    final code =
        (await AuthenticatedHttpClient.postJson(
          Uri.parse('$baseUrl/api/job/$jobId/raise-instant'),
        )).statusCode;
    if (code == 200) return _Res.ok;
    return code == 402 ? _Res.noPass : _Res.failed;
  } on NoPassException {
    return _Res.noPass;
  } catch (_) {
    return _Res.failed;
  }
}

/// 무료 예약 공고 '지금 공개' 확인 시트. 구독 혜택·이용권·7일권 중 쓸 것을 돌려준다(취소하면 null).
Future<String?> _confirmPublishNow(BuildContext context) async {
  // v3는 결제기간 제공량, 구버전은 기존 지급 이용권을 따로 사용한다.
  final SubscriptionStatus sub;
  try {
    sub = await AiApi(baseUrl).fetchMySubscription();
  } catch (_) {
    if (context.mounted) _toast(context, '이용권 정보를 불러오지 못했어요. 다시 시도해 주세요.');
    return null;
  }
  if (!context.mounted) return null;
  final isUnlimited =
      sub.active &&
      sub.plan == 'pro' &&
      (sub.entitlementVersion == 'v3' ||
          sub.entitlementVersion == null ||
          sub.entitlementVersion == 'legacy_v1');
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
    message: '12시간 기다리지 않고 지금 바로 공개해요.',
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
            : null,
  );
  return ok ? pick : null;
}
