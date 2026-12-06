// lib/presentation/chat/message_list.dart
//
// 채팅방 메시지 목록 렌더링 전담 위젯.
// - ChatMessageList   : 날짜별 그룹핑 + 메시지 버블 렌더링
// - _BotMessageBubble : 일주봇 시스템 메시지
// - _HireNudgeBubble  : 채용 확정 유도 버블

import 'package:iljujob/widget/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../contract/contract_sheets.dart';
import 'chat_translate.dart';
import 'package:iljujob/config/app_theme.dart';
import '../../data/services/work_confirmation_service.dart';
import '../../data/services/screen_analytics_service.dart';
import 'chat_room_helpers.dart';
import 'chat_room_components.dart';
import 'work_confirmation_card.dart';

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

  /// 채용 확정 유도 버블 표시 여부
  final bool showHireNudge;

  /// [채용 제안하기] 버튼 콜백 — 조건 확인 카드를 연다
  final VoidCallback? onConfirmHire;
  final List<WorkConfirmation> workConfirmations;
  final void Function(WorkConfirmation confirm)? onAcceptWorkConfirmation;
  final void Function(WorkConfirmation confirm)? onRejectWorkConfirmation;
  /// 여러 날 제안 [모두 할게요] — 열린 날짜를 차례로 수락
  final void Function(List<WorkConfirmation> open)? onAcceptAllWorkConfirmations;
  final void Function(WorkConfirmation confirm)? onNoShowWorkConfirmation;
  final VoidCallback? onWorkConfirmationsChanged;
  final void Function(WorkConfirmation confirm, String status)?
  onWorkerStatusWorkConfirmation;
  final double inputOverlayHeight;
  /// 알바생이 오늘 출근 확인(GPS)을 했다 — 근무 약속 카드가 '출근함'으로
  final bool checkedIn;

  /// 전송 실패 메시지 탭 → 재전송
  final void Function(Map<String, dynamic> msg)? onRetryMessage;

  /// 근무가 끝난 방 — 마지막 아리 안내('내일 첫 출근 안내')도 접는다. 지난 지시가 가장 크게 남아 있었다(재채점 12-06)
  final bool foldAllBots;

  const ChatMessageList({
    super.key,
    required this.messages,
    required this.scrollController,
    required this.userType,
    this.onProfileTap,
    this.targetThumbnailUrl,
    this.targetName,
    this.showHireNudge = false,
    this.onConfirmHire,
    this.workConfirmations = const [],
    this.onAcceptWorkConfirmation,
    this.onRejectWorkConfirmation,
    this.onAcceptAllWorkConfirmations,
    this.onNoShowWorkConfirmation,
    this.onWorkConfirmationsChanged,
    this.onWorkerStatusWorkConfirmation,
    this.inputOverlayHeight = 112,
    this.checkedIn = false,
    this.onRetryMessage,
    this.foldAllBots = false,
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

    // 출근확정 카드도 대화의 일부다. 예전엔 메시지를 다 그린 뒤 맨 끝에 붙여서,
    // 카드가 제안된 뒤 오간 메시지가 전부 카드 '위'로 올라갔다. 카드는 크고
    // 맨 아래에 고정돼 있으니 스크롤을 내려도 최신 메시지가 화면 밖으로 밀렸다.
    // ("출근확정카드 위로 채팅이 올라가서 안 보인다" 제보의 원인)
    // proposedAt 기준으로 제자리에 끼워넣는다. 시각을 모르는 카드만 맨 뒤로.
    // 여러 날 제안(같은 group_id)은 카드 하나로, 첫 날 자리에. 묶음 안에선 거절한 날도 보인다(모두 거절이면 숨김).
    // 사장님에겐 알바생이 거절한 제안도 '거절됨'(회색)으로 남는다 — 사라지면 무슨 일이 있었는지 모른다
    bool shown(WorkConfirmation c) => c.status != 'cancelled' || (userType == 'client' && c.isDeclinedProposal);
    final groups = groupWorkConfirmations(workConfirmations).where((g) => g.any(shown)).toList();
    final groupOf = {for (final g in groups) if (g.length > 1) g.first.id: g};
    final confirms =
        [for (final g in groups) g.first]
          ..sort((a, b) {
            final x = a.proposedAt, y = b.proposedAt;
            if (x == null && y == null) return 0;
            if (x == null) return 1;
            if (y == null) return -1;
            return x.compareTo(y);
          });

    // 메시지와 카드를 한 줄기 타임라인으로 합친다. 시각을 모르는 카드(구버전
    // 응답)는 순서를 보장할 수 없으니 맨 뒤로 보낸다.
    final undated = confirms.where((c) => c.proposedAt == null).toList();
    final timeline = <_Entry>[
      for (final d in dated) _Entry(d.date, msg: d.msg),
      for (final c in confirms)
        if (c.proposedAt != null) _Entry(c.proposedAt!, confirm: c),
    ]..sort((a, b) => a.at.compareTo(b.at));

    // 위젯이 아니라 "무엇을 그릴지"만 나열한다. 실제 위젯은 ListView.builder 가
    // 화면에 보이는 것만 만든다 — 예전엔 전체를 Column 에 즉시 생성해서
    // 메시지 500개면 위젯 500개가 항상 트리에 살아 있었다.
    final rows = <_Row>[];
    String? curKey;
    String? prevSender;

    for (final e in timeline) {
      final key = _dateKey(e.at);
      if (key != curKey) {
        rows.add(_Row.divider(key));
        curKey = key;
        prevSender = null;
      }
      if (e.confirm != null) {
        rows.add(_Row.confirm(e.confirm!, groupOf[e.confirm!.id]));
        prevSender = null; // 카드가 끼면 말풍선 묶음이 끊긴다
        continue;
      }
      final msg = e.msg!;
      final sender = msg['sender']?.toString() ?? '';
      if (sender == 'bot' || sender == 'system') {
        rows.add(_Row.bot(msg['message']?.toString() ?? ''));
      } else {
        rows.add(_Row.message(msg, e.at, sender == prevSender));
      }
      prevSender = sender;
    }

    for (final c in undated) {
      rows.add(_Row.confirm(c, groupOf[c.id]));
    }
    if (showHireNudge && onConfirmHire != null) rows.add(const _Row.nudge());

    // reverse: true — 새 메시지가 아래에 붙고, 위로 과거를 읽어도 위치가 밀리지
    // 않는다. 메시지가 적을 때 아래로 정렬되는 것도 공짜로 얻어서
    // 예전의 ConstrainedBox(minHeight) + MainAxisAlignment.end 조합이 필요없다.
    final ordered = rows.reversed.toList(growable: false);
    // 아리 안내는 가장 최근 것만 펼친다 — 끝난 일 방에 지난 '내일 첫 출근 안내'가 가장 크게 남았다(12-05 디자인 점수)
    final lastBot = ordered.indexWhere((r) => r.kind == _RowKind.bot);
    final bottomInset = MediaQuery.of(context).padding.bottom;

    // 줄마다 열쇠 — 새 메시지가 맨 아래(0번)에 끼어들어도 기존 줄의 상태(등장 애니메이션·출근 카드 진행)가 따라간다
    final keys = [for (var i = 0; i < ordered.length; i++) _rowKey(ordered[i], i)];
    final keyIndex = {for (var i = 0; i < keys.length; i++) keys[i]: i};

    return ListView.builder(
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
        final child = _buildRow(row, foldBot: row.kind == _RowKind.bot && (foldAllBots || i != lastBot));
        // 방금 오간 메시지만 아래에서 톡 올라온다 — 채팅방을 열 때 쌓인 과거 메시지는 그대로
        final fresh = row.kind == _RowKind.message &&
            DateTime.now().difference(row.when!).abs() < const Duration(seconds: 8);
        return KeyedSubtree(
          key: ValueKey<String>(keys[i]),
          child: _MessageEntrance(animate: fresh, child: child), // 늘 감싸 둔다 — 8초 뒤 트리가 바뀌어 다시 그려지지 않게
        );
      },
    );
  }

  static String _rowKey(_Row r, int i) => switch (r.kind) {
    _RowKind.message =>
      'm:${r.msg!['clientTempId'] ?? r.msg!['id'] ?? r.msg!['createdAtMs'] ?? i}',
    _RowKind.confirm => 'c:${r.confirm!.id}',
    _RowKind.divider => 'd:${r.text}',
    _RowKind.bot => 'b:${r.text.hashCode}:$i',
    _RowKind.nudge => 'n',
  };

  Widget _buildRow(_Row row, {bool foldBot = false}) {
    switch (row.kind) {
      case _RowKind.divider:
        return _DateDivider(label: row.text!);
      case _RowKind.bot:
        return _BotMessageBubble(message: row.text!, fold: foldBot);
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
        );
      case _RowKind.confirm:
        final group = row.group;
        if (group != null) {
          return WorkConfirmationGroupCard(
            items: group,
            userType: userType,
            onAccept: userType == 'worker' ? onAcceptWorkConfirmation : null,
            onReject: userType == 'worker' ? onRejectWorkConfirmation : null,
            onAcceptAll: userType == 'worker' ? onAcceptAllWorkConfirmations : null,
            checkedIn: checkedIn,
            cardFor: (c, close) => _card(c, close),
          );
        }
        return _card(row.confirm!);
      case _RowKind.nudge:
        return _HireNudgeBubble(onConfirmHire: onConfirmHire!);
    }
  }

  /// 근무 약속 카드 한 장. [close]가 있으면(여러 날 묶음의 시트) 무언가 누를 때 시트를 먼저 닫는다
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
      onChanged: run(() => onWorkConfirmationsChanged?.call()),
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

/// 메시지와 출근확정 카드를 한 줄기로 세우기 위한 타임라인 항목.
/// 둘 중 하나만 채워진다.
class _Entry {
  final DateTime at;
  final Map<String, dynamic>? msg;
  final WorkConfirmation? confirm;
  const _Entry(this.at, {this.msg, this.confirm});
}

enum _RowKind { divider, bot, message, confirm, nudge }

class _Row {
  final _RowKind kind;
  final String? text;
  final Map<String, dynamic>? msg;
  final DateTime? when;
  final bool prevSame;
  final WorkConfirmation? confirm;
  final List<WorkConfirmation>? group; // 여러 날 제안 묶음(2일 이상)

  const _Row._(
    this.kind, {
    this.text,
    this.msg,
    this.when,
    this.prevSame = false,
    this.confirm,
    this.group,
  });

  const _Row.divider(String label) : this._(_RowKind.divider, text: label);
  const _Row.bot(String message) : this._(_RowKind.bot, text: message);
  const _Row.message(Map<String, dynamic> m, DateTime w, bool prev)
    : this._(_RowKind.message, msg: m, when: w, prevSame: prev);
  const _Row.confirm(WorkConfirmation c, [List<WorkConfirmation>? g])
    : this._(_RowKind.confirm, confirm: c, group: g);
  const _Row.nudge() : this._(_RowKind.nudge);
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

  const _MessageBubble({
    required this.msg,
    required this.isMe,
    required this.isPrevSameSender,
    required this.when,
    required this.targetName,
    this.targetThumbnailUrl,
    this.onProfileTap,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final messageText = msg['message']?.toString() ?? '';
    final hasImage =
        msg['imageUrl'] != null && msg['imageUrl'].toString().isNotEmpty;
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
                                ? (isMe ? AppColors.primary : Colors.white)
                                : (isMe
                                    ? AppColors.primary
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
                                imageUrl: msg['imageUrl'].toString(),
                                heroTag: 'img_${when.millisecondsSinceEpoch}',
                              )
                              // 사장님이 보내는 건 대개 주소·계좌번호·담당자
                              // 연락처다. Text 로 두면 눈으로 보고 옮겨 적어야
                              // 했다 — 계좌번호 오타는 그대로 사고다.
                              : SelectableText(
                                messageText,
                                style: TextStyle(
                                  fontSize: AppFontSize.button,
                                  color:
                                      isMe
                                          ? Colors.white
                                          : AppColors.textPrimary,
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
                    duration: const Duration(milliseconds: 200),
                    child:
                      isFailed
                          ? GestureDetector(
                            key: const ValueKey('failed'),
                            onTap: onRetry,
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.error_outline_rounded,
                                  size: 12,
                                  color: AppColors.error,
                                ),
                                SizedBox(width: 3),
                                Text(
                                  '전송 안 됨 · 탭해서 재전송',
                                  style: TextStyle(
                                    fontSize: AppFontSize.caption,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.error,
                                  ),
                                ),
                              ],
                            ),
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
                                            ? AppColors.primary
                                            : AppColors.textTertiary,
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
  final bool fold; // 지난 안내 — 두 줄만, 누르면 펼침
  const _BotMessageBubble({required this.message, this.fold = false});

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
    final text = body.replaceFirst(RegExp(r'\s*—\s*(AI\s*)?(일주봇|아리)\s*🤖?\s*$'), '');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 300),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          // 안내 메시지는 누를 수 없다 — 파랑 대신 회색 면 (2026-10)
          decoration: BoxDecoration(
            color: AppColors.bgMuted,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          // 안내문은 '• 시간: …' 목록이 많다 — 가운데 정렬이면 글머리표가 줄마다 들쭉날쭉해진다(11-15)
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 일주봇(로봇) → 아리(일주이 얼굴): 사장님 홈의 아리와 같은 도우미(12-05 대표)
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Iljui(size: 18),
                  SizedBox(width: 5),
                  Text(
                    '아리',
                    style: TextStyle(
                      fontSize: AppFontSize.meta,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              GestureDetector(
                onTap: widget.fold ? () => setState(() => _open = !_open) : null,
                child: Text(
                  text,
                  maxLines: widget.fold && !_open ? 2 : null,
                  overflow: widget.fold && !_open ? TextOverflow.ellipsis : null,
                  style: const TextStyle(
                    fontSize: AppFontSize.body2,
                    color: AppColors.textSecondary,
                    height: 1.5,
                  ),
                ),
              ),
              if (widget.fold && !_open && (text.length > 60 || '\n'.allMatches(text).length >= 2))
                GestureDetector(
                  onTap: () => setState(() => _open = true),
                  child: const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('더 보기', style: TextStyle(fontSize: AppFontSize.body2, color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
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

// ─────────────────────────────────────────────
// 채용 제안 유도 버블
// ─────────────────────────────────────────────

class _HireNudgeBubble extends StatelessWidget {
  final VoidCallback onConfirmHire;
  const _HireNudgeBubble({required this.onConfirmHire});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          // 하늘색 4종(팔레트 밖) → 흰 카드 + 기본 테두리. 버튼만 파랑
          decoration: BoxDecoration(
            color: AppColors.bgCard,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.event_available_rounded,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  SizedBox(width: 6),
                  Text(
                    '마음에 들면 채용을 제안해 보세요',
                    style: TextStyle(
                      fontSize: AppFontSize.body2,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                '알바생이 수락하면 확정돼요.\n전날·당일 출근 확인도 알아서 물어봐요.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppFontSize.body2,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 36,
                child: ElevatedButton.icon(
                  onPressed: onConfirmHire,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  icon: const Icon(
                    Icons.event_available_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                  label: const Text(
                    '채용 제안하기'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 방금 오간 말풍선: 아래에서 살짝 올라오며 나타난다 (0.22초, 한 번만)
class _MessageEntrance extends StatelessWidget {
  final Widget child;
  final bool animate; // 처음 그려질 때만 본다 (TweenAnimationBuilder의 begin)
  const _MessageEntrance({required this.child, required this.animate});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: animate ? 0 : 1, end: 1),
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
    builder: (_, t, c) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 12 * (1 - t)), child: c),
    ),
    child: child,
  );
}
