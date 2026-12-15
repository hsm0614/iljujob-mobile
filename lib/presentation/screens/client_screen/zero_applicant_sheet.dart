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
  if (job.viewCount >= kZeroViewThreshold || rank == 1) return ZeroRx.editConditions;
  return ZeroRx.raise;
}

/// 카드 급여 아래 회색 한 줄. 권할 일이 없으면 null
String? zeroDiagnosis(Job job, {int? rank}) => switch (prescribe(job, rank: rank)) {
  ZeroRx.none => null,
  ZeroRx.raise => '본 사람이 적어요${rank != null ? ' · 근처 $rank번째' : ''}',
  ZeroRx.editConditions => '${job.viewCount}명이 보고 지나갔어요',
};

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
  const price = '8,900원';

  Future<void> raise() async {
    final ok = await runInstantPass(context, job, source: source, rank: rank);
    if (ok) onApplied?.call();
  }

  void fix() => Navigator.pushNamed(context, '/job-rescue', arguments: int.tryParse('${job.id}'));

  Widget stat(String n, String label) => Expanded(
    child: Column(children: [
      Text(n, style: AppTextStyles.h3),
      Text(label, style: AppTextStyles.caption),
    ]),
  );

  final isRaise = rx == ZeroRx.raise;
  final primaryLabel = isRaise
      ? (urgentOnly ? '가진 긴급 호출 이용권 쓰기' : '맨 위로 올리기 · $price')
      : '시간·급여 고치기';

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => AppSheetFrame(
      title: isRaise ? '아직 본 사람이 적어요' : '많이 봤는데 지원이 없어요',
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(job.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.body2),
          const SizedBox(height: 16),
          Row(children: [
            stat('${job.viewCount}명', '공고 본 사람'),
            stat('${job.applicantCount}명', '지원'),
            stat(rank != null ? '$rank번째' : '-', '근처 순위'),
          ]),
          const SizedBox(height: 16),
          Text(
            isRaise
                ? '목록 위쪽으로 올리면 더 많은 알바생이 봐요.'
                : '보고 지나갔다면 시간이나 급여가 맞지 않을 수 있어요.',
            style: AppTextStyles.body2.copyWith(color: AppColors.textBody),
          ),
          if (!isRaise && rank != 1 && !urgentOnly) ...[
            const SizedBox(height: 8),
            AppTextLink('그래도 맨 위로 올리기 · $price', onPressed: () {
              Navigator.pop(ctx);
              raise();
            }),
          ],
          if (isRaise && !urgentOnly) ...[
            const SizedBox(height: 12),
            Text(kPassRefundLine, style: AppTextStyles.caption),
          ],
        ],
      ),
      bottom: AppSheetFrame.actions(
        cancelLabel: isRaise ? '시간·급여 고치기' : null,
        onCancel: isRaise
            ? () {
                Navigator.pop(ctx);
                fix();
              }
            : null,
        confirmLabel: primaryLabel,
        onConfirm: () {
          Navigator.pop(ctx);
          if (!isRaise) {
            fix();
          } else if (urgentOnly) {
            onUseUrgent(job);
          } else {
            raise();
          }
        },
      ),
    ),
  );
}
