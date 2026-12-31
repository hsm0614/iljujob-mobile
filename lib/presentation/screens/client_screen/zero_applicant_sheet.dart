// 지원 0명 공고에 지금 할 일 하나를 권하는 시트(홈 카드·오늘 할 일·노출 시트가 같이 연다).
// 결제·적용은 instant_pass_flow.dart의 runInstantPass 한 곳 — 여기서 다시 만들지 않는다.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/config/constants.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/data/services/authenticated_http_client.dart';
import 'package:iljujob/data/services/client_tracking_service.dart';
import 'package:iljujob/presentation/screens/client_screen/client_home_screen.dart'
    show isJobPinned, isJobReserved;
import 'package:iljujob/presentation/screens/client_screen/instant_pass_flow.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/widget/app_ui.dart';

/// 누적 조회가 이 수 이상이면 '보긴 봤는데' — 노출이 아니라 조건이 문제. 임시값(데이터 쌓이면 조정)
const kZeroViewThreshold = 30;

enum ZeroRx { raise, editConditions, none }

bool _isLive0(Job j) =>
    j.status != 'closed' &&
    (j.expiresAt == null || j.expiresAt!.toUtc().isAfter(DateTime.now().toUtc()));

ZeroRx prescribe(Job job, {int? rank}) {
  if (job.applicantCount > 0 || !_isLive0(job) || isJobReserved(job) || isJobPinned(job)) {
    return ZeroRx.none;
  }
  final since = (job.publishAt ?? job.createdAt)?.toUtc();
  if (since == null || DateTime.now().toUtc().difference(since).inHours < 6) {
    return ZeroRx.none;
  }
  // 이미 유료로 올린 공고는 다시 올릴 수 없다(고정이 끝나도) — 조건만 권한다
  if (job.isPaid || job.viewCount >= kZeroViewThreshold || rank == 1) return ZeroRx.editConditions;
  return ZeroRx.raise;
}

/// 조건 고치기를 권하는데 '많이 봤다'가 아닌 경우(이미 1위·유료 공고)
bool _editWithoutViews(Job job, int? rank) => job.viewCount < kZeroViewThreshold;

/// 카드 급여 아래 회색 한 줄. 권할 일이 없으면 null
String? zeroDiagnosis(Job job, {int? rank}) => switch (prescribe(job, rank: rank)) {
  ZeroRx.none => null,
  ZeroRx.raise => '본 사람이 적어요${rank != null ? ' · 근처 ${aboutRank(rank)}' : ''}',
  ZeroRx.editConditions when !_editWithoutViews(job, rank) => '${job.viewCount}명이 보고 지나갔어요',
  ZeroRx.editConditions when rank == 1 => '이미 맨 위쪽에 있어요 · 조건을 살펴보세요',
  ZeroRx.editConditions => '아직 지원이 없어요 · 조건을 살펴보세요',
};

/// 홈 '오늘 할 일'에 올릴 공고 하나. [forPass]면 남은 바로 공개 이용권을 실제로 쓸 수 있는 공고만(순위 모름·1위·고정·유료·예약 제외)
Job? pickZeroTarget(List<Job> jobs, int? Function(Job) rankOf, {bool forPass = false}) {
  for (final j in jobs) {
    final r = rankOf(j);
    if (prescribe(j, rank: r) == ZeroRx.none) continue;
    if (forPass && (r == null || j.isPaid || pickInstantAction(j, rank: r) != InstantAction.raise)) continue;
    return j;
  }
  return null;
}

/// '시간·급여 고치기' — 그 공고 수정 화면의 근무 시간·급여 칸으로 바로(12-16 사용성 검사: 공고 살리기 화면에선 시간을 못 고쳤다)
Future<Object?> openZeroEdit(BuildContext context, Job job) =>
    Navigator.pushNamed(context, '/edit_job', arguments: {'id': job.id, 'focus': 'time'});

Future<Map<String, int>> _passRemain() async {
  try {
    final r = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/pass/remain'));
    if (r.statusCode == 200) {
      final b = jsonDecode(r.body);
      return {
        'instant': (b['instant'] as num? ?? 0).toInt(),
        'urgent': (b['urgent'] as num? ?? 0).toInt(),
      };
    }
  } catch (_) {}
  return {'instant': 0, 'urgent': 0};
}

/// [onApplied]: 맨 위로 올리기가 적용됐을 때(홈이 목록을 다시 읽는다). [onUseUrgent]: 긴급 호출 이용권만 있을 때 쓰는 기존 흐름
Future<void> showZeroApplicantSheet(
  BuildContext context,
  Job job, {
  int? rank,
  required String source,
  VoidCallback? onApplied,
  Future<void> Function(Job job)? onUseUrgent,
}) async {
  final rx = prescribe(job, rank: rank);
  if (rx == ZeroRx.none) return;
  ClientTrackingService.instance.track(
    'zero_sheet_open',
    properties: {'job_id': job.id, 'source': source, 'rx': rx.name},
  );
  final remain = await _passRemain();
  if (!context.mounted) return;
  // 바로 공개 이용권(-1은 무제한)이 없고 긴급 호출 이용권만 있으면 그걸 쓰게 한다
  final urgentOnly = remain['instant'] == 0 && remain['urgent']! > 0 && onUseUrgent != null;

  Future<void> raise() async {
    final ok = await runInstantPass(context, job, source: source, rank: rank);
    if (ok) onApplied?.call();
  }

  void fix() => openZeroEdit(context, job);

  Widget stat(String n, String label) => Expanded(
    child: Column(children: [
      Text(n, style: AppTextStyles.h3),
      Text(label, style: AppTextStyles.caption),
    ]),
  );

  final isRaise = rx == ZeroRx.raise;
  final atTop = rank == 1 && job.viewCount < kZeroViewThreshold;
  final canForceRaise = !isRaise && rank != 1 && !job.isPaid && !urgentOnly;
  final offer = (isRaise && !urgentOnly) || canForceRaise ? instantOfferLabel() : null;

  // 시트는 고른 일만 돌려주고, 그 일(결제 포함)이 끝날 때까지 이 함수가 기다린다 — 호출한 쪽이 끝난 뒤 잔액을 다시 읽는다
  final act = await showModalBottomSheet<Future<void> Function()>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => AppSheetFrame(
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(job.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.caption),
          const SizedBox(height: 4),
          Text(
            isRaise ? '아직 본 사람이 적어요' : atTop ? '이미 맨 위쪽에 있어요' : job.viewCount < kZeroViewThreshold ? '아직 지원이 없어요' : '많이 봤는데 지원이 없어요',
            style: AppTextStyles.h3,
          ),
          const SizedBox(height: 16),
          Row(children: [
            stat('${job.viewCount}명', '공고 본 사람'),
            stat('${job.applicantCount}명', '지원'),
            stat(rank != null ? aboutRank(rank) : '-', '근처 순위'),
          ]),
          const SizedBox(height: 16),
          Text(
            isRaise
                ? '목록 위쪽에 보여요.'
                : atTop
                ? '조건을 살펴보세요. 시간이나 급여가 맞지 않을 수 있어요.'
                : '시간이나 급여가 맞지 않을 수 있어요.',
            style: AppTextStyles.body2.copyWith(color: AppColors.textBody),
          ),
          const SizedBox(height: 16),
          FutureBuilder<String?>(
            future: isRaise ? offer : null,
            builder: (_, result) => AppPrimaryButton(
              label: !isRaise ? '시간·급여 고치기'
                  : urgentOnly ? '가진 긴급 호출 이용권 쓰기'
                  : result.data == null ? '맨 위로 올리기' : '맨 위로 올리기 · ${result.data}',
              onPressed: () => Navigator.pop<Future<void> Function()>(
                ctx,
                !isRaise ? () async => fix() : urgentOnly ? () => onUseUrgent(job) : raise,
              ),
            ),
          ),
          if (isRaise)
            Center(
              child: AppTextLink('시간·급여 고치기', gray: true, onPressed: () => Navigator.pop<Future<void> Function()>(ctx, () async => fix())),
            ),
          if (canForceRaise)
            Center(
              child: FutureBuilder<String?>(
                future: offer,
                builder: (_, result) => AppTextLink(
                  result.data == null ? '그래도 맨 위로 올리기' : '맨 위로 올리기 · ${result.data}',
                  gray: true,
                  onPressed: () => Navigator.pop<Future<void> Function()>(ctx, raise),
                ),
              ),
            ),
          if (isRaise && !urgentOnly) ...[
            const SizedBox(height: 8),
            Text(kPassRefundLine, style: AppTextStyles.caption),
          ],
        ],
      ),
    ),
  );
  if (act != null && context.mounted) await act();
}
