// lib/presentation/chat/message_list.dart
//
// 채팅방 메시지 목록 렌더링 전담 위젯.
// - ChatMessageList   : 날짜별 그룹핑 + 메시지 버블 렌더링
// - _BotMessageBubble : 아리(자동 안내) 메시지 — 가운데 연파랑 카드
// - PinnedWorkCard    : 알바생 채팅 맨 위 고정 근무 카드 한 장(사장님은 공고 줄을 눌러 근무 시트)

import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../contract/contract_sheets.dart';
import 'chat_translate.dart';
import 'package:iljujob/config/app_theme.dart';
import '../../data/services/work_confirmation_service.dart';
import '../../data/services/screen_analytics_service.dart';
import '../../utils/condition_guard.dart' show legalBreakMinutes;
import 'chat_room_helpers.dart';
import 'chat_room_components.dart';
import 'work_confirmation_card.dart';
import '../../widget/app_motion.dart';

// ─────────────────────────────────────────────
// 메시지 목록 메인 위젯
// ─────────────────────────────────────────────

class ChatMessageList extends StatelessWidget {
  final List<Map<String, dynamic>> messages;
  final ScrollController scrollController;
  final String userType;

  /// 상대방 프로필 탭 시 호출
  final VoidCallback? onProfileTap;

  /// 상대방 썸네일 URL
  final String? targetThumbnailUrl;

  /// 상대방 이름
  final String? targetName;

  final List<WorkConfirmation> workConfirmations;
  final void Function(WorkConfirmation confirm)? onAcceptWorkConfirmation;
  final void Function(WorkConfirmation confirm)? onRejectWorkConfirmation;
  /// 여러 날 제안 [모두 할게요] — 열린 날짜를 차례로 수락
  final void Function(List<WorkConfirmation> open)? onAcceptAllWorkConfirmations;
  final void Function(WorkConfirmation confirm)? onNoShowWorkConfirmation;
  final VoidCallback? onWorkConfirmationsChanged;
  final Future<List<WorkConfirmation>> Function()? loadWork;
  final void Function(WorkConfirmation)? onRetryCheckin;
  final void Function(WorkConfirmation confirm, String status)?
  onWorkerStatusWorkConfirmation;
  final double inputOverlayHeight;
  /// 알바생이 오늘 출근 확인(GPS)을 했다 — 근무 카드가 '출근함'으로
  final bool checkedIn;

  /// 전송 실패 메시지 탭 → 재전송
  final void Function(Map<String, dynamic> msg)? onRetryMessage;
  /// 전송 실패 메시지 [지우기] — 이 휴대폰에만 있던 것이라 상대에겐 간 적이 없다
  final void Function(Map<String, dynamic> msg)? onDeleteMessage;

  /// 근무가 끝난 방 — 마지막 아리 안내('내일 첫 출근 안내')도 접는다. 지난 지시가 가장 크게 남아 있었다(재채점 12-06)
  final bool foldAllBots;
  final bool hideWorkCard;

  const ChatMessageList({
    super.key,
    required this.messages,
    required this.scrollController,
    required this.userType,
    this.onProfileTap,
    this.targetThumbnailUrl,
    this.targetName,
    this.workConfirmations = const [],
    this.onAcceptWorkConfirmation,
    this.onRejectWorkConfirmation,
    this.onAcceptAllWorkConfirmations,
    this.onNoShowWorkConfirmation,
    this.onWorkConfirmationsChanged,
    this.loadWork,
    this.onRetryCheckin,
    this.onWorkerStatusWorkConfirmation,
    this.inputOverlayHeight = 112,
    this.checkedIn = false,
    this.onRetryMessage,
    this.onDeleteMessage,
    this.foldAllBots = false,
    this.hideWorkCard = false,
  });

  // ── 날짜 키 계산
  String _dateKey(DateTime date) {
    final now = DateTime.now();
    if (DateUtils.isSameDay(date, now)) return '오늘';
    if (DateUtils.isSameDay(
      date,
      DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1)),
    )) {
      return '어제';
    }
    return DateFormat('MM/dd').format(date);
  }

  // ── 메시지에서 DateTime 추출
  DateTime _messageDate(Map<String, dynamic> msg) {
    final ms = msg['createdAtMs'];
    if (ms is int && ms > 0) {
      return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
    }
    final iso = msg['createdAt'];
    if (iso is String && iso.isNotEmpty) {
      final dt = DateTime.tryParse(iso);
      if (dt != null) return dt.toLocal();
    }
    return parseServerTime(
          msg['timestamp'] ?? msg['created_at'] ?? msg['sent_at'],
        ) ??
        DateTime.now();
  }

  @override
  Widget build(BuildContext context) {
    // 정렬·그룹핑은 여기서 딱 한 번. 예전엔 dateKeys 정렬의 비교자 안에서
    // 그날 메시지를 매번 다시 정렬하고 루프에서 또 정렬해서,
    // 메시지가 하나 도착할 때마다 이 전부가 다시 돌았다.
    final dated = <_Dated>[for (final m in messages) _Dated(m, _messageDate(m))]
      ..sort((a, b) => a.date.compareTo(b.date));

    // 위젯이 아니라 "무엇을 그릴지"만 나열한다. 실제 위젯은 ListView.builder 가
    // 화면에 보이는 것만 만든다 — 예전엔 전체를 Column 에 즉시 생성해서
    // 메시지 500개면 위젯 500개가 항상 트리에 살아 있었다.
    final rows = <_Row>[];
    String? curKey;
    String? prevSender;

    for (final e in dated) {
      final key = _dateKey(e.date);
      if (key != curKey) {
        rows.add(_Row.divider(key));
        curKey = key;
        prevSender = null;
      }
      final msg = e.msg;
      final sender = msg['sender']?.toString() ?? '';
      if (sender == 'bot' || sender == 'system') {
        final hasTime =
            msg['createdAtMs'] != null ||
            msg['createdAt'] != null ||
            msg['timestamp'] != null ||
            msg['created_at'] != null ||
            msg['sent_at'] != null;
        rows.add(
          _Row.bot(msg['message']?.toString() ?? '', hasTime ? e.date : null),
        );
      } else {
        rows.add(_Row.message(msg, e.date, sender == prevSender));
      }
      prevSender = sender;
    }

    final shownRows = _foldAriIntro(rows);

    // reverse: true — 새 메시지가 아래에 붙고, 위로 과거를 읽어도 위치가 밀리지
    // 않는다. 메시지가 적을 때 아래로 정렬되는 것도 공짜로 얻어서
    // 예전의 ConstrainedBox(minHeight) + MainAxisAlignment.end 조합이 필요없다.
    final ordered = shownRows.reversed.toList(growable: false);
    // 아리 안내는 가장 최근 것만 펼친다 — 끝난 일 방에 지난 '내일 첫 출근 안내'가 가장 크게 남았다(12-05 디자인 점수)
    // 알바생은 아직 답 안 한 아리 질문을 접지 않는다 — 자기가 답한 뒤의 지난 질문만 접는다(12-06 대표)
    final lastBot = ordered.indexWhere((r) => r.kind == _RowKind.bot);
    final lastMine = userType == 'worker'
        ? ordered.indexWhere((r) => r.kind == _RowKind.message && r.msg?['sender']?.toString() == 'worker')
        : -1;
    bool fold(int i) => i != lastBot && (userType != 'worker' || (lastMine >= 0 && i > lastMine));
    final bottomInset = MediaQuery.of(context).padding.bottom;

    // 줄마다 열쇠 — 새 메시지가 맨 아래(0번)에 끼어들어도 기존 줄의 상태(등장 애니메이션·출근 카드 진행)가 따라간다
    final keys = [for (var i = 0; i < ordered.length; i++) _rowKey(ordered[i], i)];
    final keyIndex = {for (var i = 0; i < keys.length; i++) keys[i]: i};

    final list = ListView.builder(
      controller: scrollController,
      reverse: true,
      findChildIndexCallback: (k) => k is ValueKey<String> ? keyIndex[k.value] : null,
      padding: EdgeInsets.only(
        left: 8,
        right: 8,
        top: 4,
        bottom: inputOverlayHeight + bottomInset,
      ),
      itemCount: ordered.length,
      itemBuilder: (context, i) {
        final row = ordered[i];
        final child = _buildRow(row, foldBot: row.kind == _RowKind.bot && (foldAllBots || fold(i)));
        // 방금 오간 메시지만 아래에서 톡 올라온다 — 채팅방을 열 때 쌓인 과거 메시지는 그대로
        final fresh = row.kind == _RowKind.message &&
            DateTime.now().difference(row.when!).abs() < const Duration(seconds: 8);
        return KeyedSubtree(
          key: ValueKey<String>(keys[i]),
          child: _MessageEntrance(animate: fresh, child: child), // 늘 감싸 둔다 — 8초 뒤 트리가 바뀌어 다시 그려지지 않게
        );
      },
    );
    // 사장님은 고정 카드 없이 공고 줄을 눌러 시트를 연다(12-06 대표 "난잡해") — 띠 하나 줄이기
    final pinned = !hideWorkCard && userType == 'worker' ? pinnedWorkGroup(_groups) : null;
    if (pinned == null) return list;
    final open = pinned.where((c) => c.status == 'proposed' && !c.isExpiredProposal).toList();
    return Column(
      children: [
        PinnedWorkCard(
          group: pinned,
          userType: userType,
          checkedIn: checkedIn,
          onOpen: openWorkSheet,
          onAccept: open.length == 1 ? () => onAcceptWorkConfirmation?.call(open.first) : null,
          onReject: open.length == 1 ? () => onRejectWorkConfirmation?.call(open.first) : null,
          onAcceptAll: open.length > 1 ? () => onAcceptAllWorkConfirmations?.call(open) : null,
        ),
        Expanded(child: list),
      ],
    );
  }

  /// 근무 카드 묶음. 여러 날 제안(같은 group_id)은 한 묶음. 사장님에겐 알바생이 거절한 제안도 '거절됨'(회색)으로 남는다
  List<List<WorkConfirmation>> get _groups => _groupsFor(workConfirmations);

  List<List<WorkConfirmation>> _groupsFor(List<WorkConfirmation> items) {
    bool shown(WorkConfirmation c) => c.status != 'cancelled' || (userType == 'client' && c.isDeclinedProposal);
    return groupWorkConfirmations(items).where((g) => g.any(shown)).toList();
  }

  /// 보여 줄 근무 카드가 있나 — 사장님 공고 줄을 누를 수 있게 할지
  bool get hasWork => _groups.isNotEmpty;

  /// 근무 카드 전체(지금 것 먼저, 지난 것 아래) — 알바생 고정 카드·사장님 공고 줄이 연다. 무언가 누르면 시트부터 닫는다
  Future<void> openWorkSheet(BuildContext context) async {
    List<List<WorkConfirmation>> groups;
    try {
      groups = loadWork == null ? _groups : _groupsFor(await loadWork!());
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('근무 정보를 불러오지 못했어요. 다시 열어 주세요.')));
      return;
    }
    if (!context.mounted) return;
    if (groups.isEmpty) return Future.value();
    final pinned = pinnedWorkGroup(groups);
    return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) {
      void close() {
        final r = ModalRoute.of(ctx);
        if (r == null || !r.isActive) return;
        r.isCurrent ? Navigator.pop(ctx) : Navigator.of(ctx).removeRoute(r);
      }
      final ordered = [if (pinned != null) pinned, ...groups.reversed.where((g) => !identical(g, pinned))];
      // 공용 시트 틀(제목 + 닫기 · 본문 스크롤). 카드 바깥 여백 16 + 4 = 좌우 20
      return AppSheetFrame(
        title: '근무',
        bodyPadding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final g in ordered)
              g.length > 1
                  ? WorkConfirmationGroupCard(
                    items: g,
                    userType: userType,
                    onAccept: userType == 'worker' ? (c) { close(); onAcceptWorkConfirmation?.call(c); } : null,
                    onReject: userType == 'worker' ? (c) { close(); onRejectWorkConfirmation?.call(c); } : null,
                    onAcceptAll: userType == 'worker' ? (o) { close(); onAcceptAllWorkConfirmations?.call(o); } : null,
                    checkedIn: checkedIn,
                    cardFor: (c, closeDay) => _card(c, () { closeDay(); close(); }),
                  )
                  : _card(g.first, close),
          ],
        ),
      );
    },
  );
  }

  static String _rowKey(_Row r, int i) => switch (r.kind) {
    _RowKind.message =>
      'm:${r.msg!['clientTempId'] ?? r.msg!['id'] ?? r.msg!['createdAtMs'] ?? i}',
    _RowKind.divider => 'd:${r.text}',
    _RowKind.bot => 'b:${r.text.hashCode}:$i',
    _RowKind.ariFold => 'f',
  };

  Widget _buildRow(_Row row, {bool foldBot = false}) {
    switch (row.kind) {
      case _RowKind.divider:
        return _DateDivider(label: row.text!);
      case _RowKind.bot:
        return _BotMessageBubble(
          message: row.text!,
          when: row.when,
          fold: foldBot,
        );
      case _RowKind.message:
        final msg = row.msg!;
        final sender = msg['sender']?.toString() ?? '';
        return _MessageBubble(
          msg: msg,
          isMe: sender == (userType == 'worker' ? 'worker' : 'client'),
          isPrevSameSender: row.prevSame,
          when: row.when!,
          targetThumbnailUrl: targetThumbnailUrl,
          targetName: targetName ?? (userType == 'worker' ? '기업' : '알바생'),
          onProfileTap: onProfileTap,
          onRetry: onRetryMessage == null ? null : () => onRetryMessage!(msg),
          onDelete: onDeleteMessage == null ? null : () => onDeleteMessage!(msg),
        );
      case _RowKind.ariFold:
        return _AriFold(
          bots: row.folded.where((r) => r.kind == _RowKind.bot).length,
          build: () => [for (final r in row.folded) _buildRow(r, foldBot: true)],
        );
    }
  }

  /// 근무 카드 한 장. [close]가 있으면(여러 날 묶음의 시트) 무언가 누를 때 시트를 먼저 닫는다
  Widget _card(WorkConfirmation confirm, [VoidCallback? close]) {
    VoidCallback run(void Function() f) => () {
      close?.call();
      f();
    };
    final worker = userType == 'worker';
    return WorkConfirmationCard(
      confirm: confirm,
      userType: userType,
      checkedIn: checkedIn,
      onAccept: worker && confirm.status == 'proposed'
          ? run(() => onAcceptWorkConfirmation?.call(confirm))
          : null,
      onReject: worker && confirm.status == 'proposed'
          ? run(() => onRejectWorkConfirmation?.call(confirm))
          : null,
      onNoShow: userType == 'client'
          ? run(() => onNoShowWorkConfirmation?.call(confirm))
          : null,
      onWorkerStatus: worker && onWorkerStatusWorkConfirmation != null
          ? (s) => run(() => onWorkerStatusWorkConfirmation!(confirm, s))()
          : null,
      onRetryCheckin: run(() => onRetryCheckin?.call(confirm)),
      onChanged: run(() => onWorkConfirmationsChanged?.call()),
    );
  }
}

// ─────────────────────────────────────────────
// 채팅 맨 위 고정 근무 카드
// ─────────────────────────────────────────────

bool _live(WorkConfirmation c) => c.progressStep >= 1 && c.progressStep <= 3;

/// 고정할 묶음 하나: 진행 중(제안·확정·출근)인 것 중 가장 최근. 끝난 근무만 있으면 고정하지 않는다
/// (12-06 대표: 11/16에 끝난 카드가 맨 위에 남아 '방금 한 일'이 안 보였다)
List<WorkConfirmation>? pinnedWorkGroup(List<List<WorkConfirmation>> groups) {
  DateTime at(List<WorkConfirmation> g) => g.first.proposedAt ?? DateTime(0);
  final live = groups.where((g) => g.any(_live)).toList();
  if (live.isEmpty) return null;
  return live.reduce((a, b) => at(b).isBefore(at(a)) ? a : b);
}

/// 제안 총액 '총 48,000원'(여러 날 'N일 총 M원'). 시급은 근무 시간(법정 휴게 뺌) × 시급,
/// 일급은 그대로(단위는 payUnit — 옛 제안만 2만 원 기준으로 짐작). 시간을 못 읽거나 주급·월급이면 ''
String proposalTotalText(List<WorkConfirmation> open) {
  if (open.isEmpty) return '';
  final c = open.first;
  int? mins(String t) {
    final p = t.split(':');
    final h = int.tryParse(p.first), m = p.length > 1 ? int.tryParse(p[1]) : null;
    return h == null || m == null ? null : h * 60 + m;
  }
  final int day;
  final unit = c.payUnit;
  if (unit == '주급' || unit == '월급') return ''; // 하루치로 셀 수 없다 — 카드가 '월급 N원'으로 보인다
  if (unit == '일급') {
    day = c.hourlyWage;
  } else {
    final s = mins(c.startTime), e = mins(c.endTime);
    if (s == null || e == null || c.hourlyWage <= 0) return '';
    final span = e > s ? e - s : e - s + 1440; // 밤샘
    day = ((span - legalBreakMinutes(span)) * c.hourlyWage / 60).round();
  }
  final total = NumberFormat('#,###').format(day * open.length);
  return open.length > 1 ? '${open.length}일 총 $total원' : '총 $total원';
}

/// 수락 완료 화면의 급여 칸 — 약속 단위 그대로('시급 20,000원 · 총 160,000원', '월급 2,500,000원').
/// 금액 크기로 단위를 짐작하면 시급 2만 원이 '일급 2만 원', 월급이 '일급'으로 보였다(12-16 출시 전 검사)
(String, String) acceptedPayFact(List<WorkConfirmation> days) {
  final c = days.first;
  final unit = c.payUnit;
  final total = unit == '시급' || days.length > 1 ? proposalTotalText(days) : '';
  return (unit, '${NumberFormat('#,###').format(c.hourlyWage)}원${total.isEmpty ? '' : ' · $total'}');
}

/// 한 줄 요약 카드. 누르면 근무 카드 전체를 시트로 연다.
/// 알바생에게 답할 제안이 하루면 [어려워요][1/17(일) 할게요]를 카드에서 바로, 여러 날이면 [날짜별로 답하기]로 시트를 연다(12-25)
class PinnedWorkCard extends StatelessWidget {
  final List<WorkConfirmation> group;
  final String userType;
  final bool checkedIn;
  final void Function(BuildContext context) onOpen;
  final VoidCallback? onAccept;
  final VoidCallback? onReject;
  final VoidCallback? onAcceptAll;

  const PinnedWorkCard({
    super.key,
    required this.group,
    required this.userType,
    required this.onOpen,
    this.checkedIn = false,
    this.onAccept,
    this.onReject,
    this.onAcceptAll,
  });

  @override
  Widget build(BuildContext context) {
    final c = group.firstWhere(_live, orElse: () => group.last);
    final arrived = isArrived(c, checkedIn: checkedIn);
    final label = workPlainLabel(c, worker: userType == 'worker', arrived: arrived);
    final faded = c.isExpiredProposal || c.isDeclinedProposal || c.progressStep < 0;
    String day(String raw) {
      final d = DateTime.tryParse(raw.split('T').first);
      return d == null ? raw : DateFormat('M월 d일(E)', 'ko_KR').format(d);
    }
    String hm(String t) => t.length >= 5 ? t.substring(0, 5) : t;
    final open = group.where((x) => x.status == 'proposed' && !x.isExpiredProposal).toList();
    final days = open.isNotEmpty && userType == 'worker' ? open : group.where(_live).toList();
    final many = group.length > 1;
    final when = !many || days.isEmpty
        ? day(c.workDate)
        : days.length <= 3
        ? days.map((x) => shortDay(x.workDate)).join('·')
        : '${shortDay(days.first.workDate)} 외 ${days.length - 1}일';
    final answer = userType == 'worker' && open.isNotEmpty && (onAccept != null || onAcceptAll != null);
    final amount = answer ? proposalTotalText(open) : '';
    // 확정된 날과 섞이면 어느 날 금액인지 같이
    final total = amount.isNotEmpty && many && open.length == 1 ? '${shortDay(open.first.workDate)} $amount' : amount;
    // 계약서가 붙은 제안 — [할게요]가 곧 서명 동의다. 카드에서 바로 눌러도 알게(§7-15)
    final contract = answer && onAcceptAll == null && open.any((x) => x.contractStatus == 'client_signed');
    final totalText = Text(
      total,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
    );
    return Material(
      color: AppColors.bgCard,
      child: Container(
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border, width: 0.7))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: () => onOpen(context),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                child: Row(
                  children: [
                    Icon(Icons.event_available_rounded, size: 20, color: faded ? AppColors.textTertiary : AppColors.textPrimary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${answer ? '근무 제안' : '근무'} · $when',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${hm(c.startTime)}~${hm(c.endTime)} · ${many ? workDaysLine(group, worker: userType == 'worker', checkedIn: checkedIn) : label}',
                            maxLines: many ? 3 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontWeight: FontWeight.w600,
                              color: faded ? AppColors.textTertiary : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, size: 22, color: AppColors.textTertiary),
                  ],
                ),
              ),
            ),
            if (contract)
              // 버튼이 길어져(동의하고 할게요) 총액이 밀리지 않게 — 총액·안내 한 줄씩, 버튼은 아래 한 줄
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (total.isNotEmpty) totalText,
                    Text(keepWords('근로계약서가 함께 왔어요 · 누르면 본인인증 후 서명해요'), style: AppTextStyles.caption),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: AppGrayButton(label: '어려워요', height: 48, onPressed: onReject)),
                        const SizedBox(width: 6),
                        Expanded(flex: 2, child: AppPrimaryButton(label: '동의하고 할게요', height: 48, onPressed: onAccept)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(keepWords(_cancelNote), style: AppTextStyles.caption),
                  ],
                ),
              )
            else if (answer)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (total.isNotEmpty) ...[totalText, const SizedBox(height: 8)],
                    if (onAcceptAll != null)
                      SizedBox(
                        width: double.infinity,
                        child: AppPrimaryButton(label: '날짜별로 답하기', height: 48, onPressed: () => onOpen(context)),
                      )
                    else
                      Row(
                        children: [
                          Expanded(child: AppGrayButton(label: '어려워요', height: 48, onPressed: onReject)),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: AppPrimaryButton(label: '${shortDay(open.first.workDate)} 할게요', height: 48, onPressed: onAccept),
                          ),
                        ],
                      ),
                    const SizedBox(height: 6),
                    Text(keepWords(_cancelNote), style: AppTextStyles.caption),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────
// 목록 항목 — 위젯이 아니라 "무엇을 그릴지"만 담는다
// ─────────────────────────────────────────────

class _Dated {
  final Map<String, dynamic> msg;
  final DateTime date;
  const _Dated(this.msg, this.date);
}

enum _RowKind { divider, bot, message, ariFold }

class _Row {
  final _RowKind kind;
  final String? text;
  final Map<String, dynamic>? msg;
  final DateTime? when;
  final bool prevSame;
  final List<_Row> folded; // ariFold: 접어 둔 줄들

  const _Row._(
    this.kind, {
    this.text,
    this.msg,
    this.when,
    this.prevSame = false,
    this.folded = const [],
  });

  const _Row.divider(String label) : this._(_RowKind.divider, text: label);
  const _Row.bot(String message, DateTime? when)
    : this._(_RowKind.bot, text: message, when: when);
  const _Row.message(Map<String, dynamic> m, DateTime w, bool prev)
    : this._(_RowKind.message, msg: m, when: w, prevSame: prev);
  const _Row.ariFold(List<_Row> rows) : this._(_RowKind.ariFold, folded: rows);
}

/// 사장님이 처음 말하기 전까지(= 아리가 대신 묻던 구간)의 줄을 한 줄로 접는다(12-06 대표 "채팅방이 엄청 난잡해").
/// 사장님이 아직 말 안 했으면(아리가 묻는 중이거나 막 끝남) 그대로 둔다 — 지금 읽을 내용이라서. 아리 말이 2개 미만이면 접지 않는다
List<_Row> _foldAriIntro(List<_Row> rows) {
  final owner = rows.indexWhere((r) => r.kind == _RowKind.message && r.msg?['sender']?.toString() == 'client');
  if (owner <= 0) return rows;
  var start = rows.indexWhere((r) => r.kind != _RowKind.divider);
  if (start < 0 || start >= owner) return rows;
  // 첫 줄 앞 날짜 줄은 밖에 남긴다. 접는 구간 끝의 날짜 줄(사장님 첫 말 바로 위)도 밖에 남긴다
  var end = owner;
  while (end > start && rows[end - 1].kind == _RowKind.divider) {
    end--;
  }
  final span = rows.sublist(start, end);
  if (span.where((r) => r.kind == _RowKind.bot).length < 2) return rows;
  return [...rows.sublist(0, start), _Row.ariFold(span), ...rows.sublist(end)];
}

// ─────────────────────────────────────────────
// 날짜 구분선
// ─────────────────────────────────────────────

class _DateDivider extends StatelessWidget {
  final String label;
  const _DateDivider({required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        // 회색 알약 → 글자만 (흰 바탕 채팅)
        child: Text(label, style: AppTextStyles.caption),
      ),
    );
  }
}

// ─────────────────────────────────────────────
// 개별 메시지 버블
// ─────────────────────────────────────────────

class _MessageBubble extends StatelessWidget {
  final Map<String, dynamic> msg;
  final bool isMe;
  final bool isPrevSameSender;
  final DateTime when;
  final String? targetThumbnailUrl;
  final String targetName;
  final VoidCallback? onProfileTap;
  final VoidCallback? onRetry;
  final VoidCallback? onDelete;

  const _MessageBubble({
    required this.msg,
    required this.isMe,
    required this.isPrevSameSender,
    required this.when,
    required this.targetName,
    this.targetThumbnailUrl,
    this.onProfileTap,
    this.onRetry,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final messageText = msg['message']?.toString() ?? '';
    final localPath = msg['localPath']?.toString(); // 방금 고른 사진 — 올라가기 전에도, 실패해도 남는다
    final hasImage =
        localPath != null || (msg['imageUrl'] != null && msg['imageUrl'].toString().isNotEmpty);
    final isPending = msg['pending'] == true;
    final isFailed = msg['failed'] == true;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment:
            isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          // 상대방 아바타
          if (!isMe && !isPrevSameSender) ...[
            const SizedBox(width: 4),
            GestureDetector(
              onTap: onProfileTap ?? () {},
              child: CircleAvatar(
                radius: 16,
                // 앱바 아바타와 같은 회색 (기본값은 연파랑이라 둘이 달랐다)
                backgroundColor: AppColors.bgMuted,
                backgroundImage:
                    (targetThumbnailUrl != null &&
                            targetThumbnailUrl!.isNotEmpty)
                        ? NetworkImage(targetThumbnailUrl!)
                        : null,
                child:
                    (targetThumbnailUrl == null || targetThumbnailUrl!.isEmpty)
                        ? const Icon(
                          Icons.person_rounded,
                          size: 18,
                          color: AppColors.textDisabled,
                        )
                        : null,
              ),
            ),
            const SizedBox(width: 6),
          ] else if (!isMe && isPrevSameSender) ...[
            const SizedBox(width: 46),
          ],

          Flexible(
            child: Column(
              crossAxisAlignment:
                  isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                // 상대방 이름 (첫 메시지만)
                if (!isMe && !isPrevSameSender)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 2),
                    child: Text(
                      targetName,
                      style: const TextStyle(
                        fontSize: AppFontSize.caption,
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),

                // 버블 (전송 실패 시 탭 → 재전송)
                GestureDetector(
                  onTap: isFailed ? onRetry : null,
                  child: Opacity(
                    opacity: isPending ? 0.6 : 1,
                    child: Container(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width * 0.7,
                      ),
                      decoration: BoxDecoration(
                        color:
                            hasImage
                                ? Colors.transparent
                                : (isMe
                                    ? AppColors.primaryLight
                                    : AppColors.bgMuted),
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(14),
                          topRight: const Radius.circular(14),
                          bottomLeft: Radius.circular(
                            isMe ? 14 : (isPrevSameSender ? 4 : 14),
                          ),
                          bottomRight: Radius.circular(
                            isMe ? (isPrevSameSender ? 4 : 14) : 14,
                          ),
                        ),
                        border:
                            isFailed
                                ? Border.all(
                                  color: AppColors.error.withValues(
                                    alpha: 0.55,
                                  ),
                                  width: 1,
                                )
                                : null,
                      ),
                      child:
                          hasImage
                              ? ChatImageBubble(
                                imageUrl: '${msg['imageUrl'] ?? ''}',
                                localPath: localPath,
                                heroTag: 'img_${when.millisecondsSinceEpoch}',
                              )
                              // 사장님이 보내는 건 대개 주소·계좌번호·담당자
                              // 연락처다. Text 로 두면 눈으로 보고 옮겨 적어야
                              // 했다 — 계좌번호 오타는 그대로 사고다.
                              : SelectableText(
                                messageText,
                                style: TextStyle(
                                  fontSize: AppFontSize.button,
                                  color: AppColors.textPrimary,
                                ),
                                // 길게 눌러 [번역] — 외국인 알바생과 사장님 사이 (상대 메시지만)
                                contextMenuBuilder: (ctx, st) => AdaptiveTextSelectionToolbar.buttonItems(
                                  anchors: st.contextMenuAnchors,
                                  buttonItems: [
                                    ...st.contextMenuButtonItems,
                                    if (!isMe)
                                      ContextMenuButtonItem(
                                        label: '번역',
                                        onPressed: () {
                                          ContextMenuController.removeAny();
                                          showChatTranslation(context, messageText);
                                        },
                                      ),
                                  ],
                                ),
                              ),
                    ),
                  ),
                ),

                // 시간 + 읽음/전송 상태 표시
                Padding(
                  padding: EdgeInsets.only(
                    right: isMe ? 6 : 0,
                    left: isMe ? 0 : 6,
                    top: 2,
                  ),
                  // 전송 중… → 시간으로 부드럽게 바뀐다
                  child: AnimatedSwitcher(
                    duration: AppMotion.fast,
                    child:
                      isFailed
                          ? Wrap(
                            key: const ValueKey('failed'),
                            crossAxisAlignment: WrapCrossAlignment.center,
                            alignment: WrapAlignment.end,
                            children: [
                              const Text(
                                '전송 실패',
                                style: TextStyle(
                                  fontSize: AppFontSize.meta, fontWeight: FontWeight.w600, color: AppColors.error,
                                ),
                              ),
                              if (onDelete != null)
                                TextButton(
                                  onPressed: onDelete,
                                  style: TextButton.styleFrom(foregroundColor: AppColors.textSecondary, minimumSize: const Size(48, 48)),
                                  child: const Text('지우기'),
                                ),
                              TextButton(
                                onPressed: onRetry,
                                style: TextButton.styleFrom(foregroundColor: AppColors.primaryDark, minimumSize: const Size(48, 48)),
                                child: const Text('다시 보내기'),
                              ),
                            ],
                          )
                          : isPending
                          ? const Text(
                            '전송 중…',
                            key: ValueKey('pending'),
                            style: TextStyle(
                              fontSize: AppFontSize.caption,
                              color: AppColors.textTertiary,
                            ),
                          )
                          : Row(
                            key: const ValueKey('sent'),
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment:
                                isMe
                                    ? MainAxisAlignment.end
                                    : MainAxisAlignment.start,
                            children: [
                              Text(
                                DateFormat('a h:mm', 'ko_KR').format(when),
                                style: const TextStyle(
                                  fontSize: AppFontSize.caption,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              if (isMe) ...[
                                const SizedBox(width: 6),
                                Text(
                                  (msg['is_read'] == 1 ||
                                          msg['is_read'] == true)
                                      ? '읽음'
                                      : '안읽음',
                                  style: TextStyle(
                                    fontSize: AppFontSize.caption,
                                    color:
                                        (msg['is_read'] == 1 ||
                                                msg['is_read'] == true)
                                            ? AppColors.textTertiary
                                            : AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────
// 봇(시스템) 메시지 버블
// ─────────────────────────────────────────────

class _BotMessageBubble extends StatefulWidget {
  final String message;
  final DateTime? when;
  final bool fold; // 지난 안내 — 두 줄만, 누르면 펼침
  const _BotMessageBubble({
    required this.message,
    this.when,
    this.fold = false,
  });

  @override
  State<_BotMessageBubble> createState() => _BotMessageBubbleState();
}

class _BotMessageBubbleState extends State<_BotMessageBubble> {
  bool _open = false;
  String get message => widget.message;

  // 서버가 링크 대신 '(계약서 #번호)'만 남긴다 — 누를 때 로그인 상태로 10분 링크를 받는다
  static final _contractRef = RegExp(r'\s*\(계약서 #(\d+)\)');

  // 첫 출근 전날 브리핑(서버 lib/firstDayBrief.js 머리글) — 화면에 뜬 걸 '읽음'으로 한 번만 센다
  static final _briefLogged = <int>{};

  @override
  Widget build(BuildContext context) {
    if (message.startsWith('내일 첫 출근 안내') && _briefLogged.add(message.hashCode)) {
      ScreenAnalyticsService.instance.logEvent('first_shift_briefing_read');
    }
    final m = _contractRef.firstMatch(message);
    final contractId = m == null ? null : int.tryParse(m.group(1)!);
    final body = m == null ? message : message.replaceFirst(m.group(0)!, '').trim();
    // 머리글에 '일주봇'이 이미 있다 — 서버 문구 끝의 '— 일주봇 🤖' 서명은 한 번 더 말하는 셈이라 뗀다(지난 메시지 포함)
    final text = body.replaceFirst(RegExp(r'\s*[—–-]\s*(AI\s*)?(일주봇|아리)\s*🤖?\s*$'), '');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
      child: Center(
        // 글 길이와 상관없이 한 너비 — 짧은 말은 좁고 긴 말은 넓어서 들쭉날쭉했다(12-06 대표)
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
          // 아리 말은 말풍선이 아니라 가운데 연파랑 카드 — 사장님·알바생 말과 한눈에 갈리게(12-06 대표 "구분이 안 돼")
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.primaryMid),
          ),
          // 안내문은 '• 시간: …' 목록이 많다 — 가운데 정렬이면 글머리표가 줄마다 들쭉날쭉해진다(11-15)
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Iljui(size: 18),
                  const SizedBox(width: 5),
                  const Text(
                    '아리',
                    style: TextStyle(
                      fontSize: AppFontSize.caption,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  if (widget.when != null)
                    Text(
                      DateFormat('a h:mm', 'ko_KR').format(widget.when!),
                      style: const TextStyle(
                        fontSize: AppFontSize.caption,
                        color: AppColors.textTertiary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              GestureDetector(
                onTap: widget.fold ? () => setState(() => _open = !_open) : null,
                child: Text(
                  text,
                  maxLines: widget.fold && !_open ? 2 : null,
                  overflow: widget.fold && !_open ? TextOverflow.ellipsis : null,
                  style: const TextStyle(
                    fontSize: AppFontSize.meta,
                    color: AppColors.textPrimary,
                    height: 1.5,
                  ),
                ),
              ),
              if (widget.fold && !_open && (text.length > 60 || '\n'.allMatches(text).length >= 2))
                GestureDetector(
                  onTap: () => setState(() => _open = true),
                  child: const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('더 보기', style: TextStyle(fontSize: AppFontSize.meta, color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                  ),
                ),
              // 서명 끝난 근로계약서 — 일주봇이 양쪽 채팅방에 올린 PDF(교부)
              if (contractId != null) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => openLaborContractPdf(context, contractId),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('근로계약서 PDF 저장'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 방금 오간 말풍선: 입력창 쪽(아래)에서 10px 올라오며 나타난다 (base, 한 번만 — 채팅 움직임은 280ms 이하)
class _MessageEntrance extends StatelessWidget {
  final Widget child;
  final bool animate; // 처음 그려질 때만 본다 (TweenAnimationBuilder의 begin)
  const _MessageEntrance({required this.child, required this.animate});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: animate && !AppMotion.reduced(context) ? 0 : 1, end: 1),
    duration: AppMotion.base,
    curve: AppMotion.out,
    builder: (_, t, c) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 10 * (1 - t)), child: c),
    ),
    child: child,
  );
}

/// 아리가 먼저 묻던 구간을 접은 한 줄. 누르면 펼친다
class _AriFold extends StatefulWidget {
  final int bots;
  final List<Widget> Function() build;
  const _AriFold({required this.bots, required this.build});
  @override
  State<_AriFold> createState() => _AriFoldState();
}

class _AriFoldState extends State<_AriFold> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final head = Semantics(
      button: true,
      child: InkWell(
        onTap: () => setState(() => _open = !_open),
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Iljui(size: 16),
              const SizedBox(width: 6),
              Text(
                _open ? '아리가 먼저 물어본 내용 접기' : '아리가 먼저 물어봤어요 · 펼치기',
                style: const TextStyle(fontSize: AppFontSize.meta, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
              ),
              Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: AppColors.textTertiary),
            ],
          ),
        ),
      ),
    );
    if (!_open) return head;
    return Column(mainAxisSize: MainAxisSize.min, children: [head, ...widget.build()]);
  }
}

/// [할게요] 아래 한 줄 — 감점 안내는 지원할 때가 아니라 수락하는 자리에서(12-06 대표 결정)
const _cancelNote = '[어려워요]를 눌러도 감점은 없어요'; // 수락 뒤 취소 감점은 [할게요] 다음 확인 창에서
