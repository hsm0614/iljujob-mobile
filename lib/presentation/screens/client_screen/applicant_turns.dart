part of 'applicant_management_screen.dart';

typedef _Entry = (ApplicantModel, JobApplicantGroup);
typedef _MessageKey = (int, int, DateTime?, String?);
/// 일부러 안 읽고 접어 둔 답장(12-16 대표). 그 사람이 새 메시지를 보내면 키가 바뀌어 다시 '답장할 사람'으로 올라온다
String _foldKey(_Entry e) => '${e.$2.jobId}:${e.$1.workerId}:${e.$1.lastSentAt?.toIso8601String()}';
_MessageKey _messageKey(_Entry e) => (
  e.$2.jobId,
  e.$1.workerId,
  e.$1.lastSentAt,
  e.$1.lastMessage,
);

Future<List<JobApplicantGroup>> _loadApplicants() async {
  final prefs = await SharedPreferences.getInstance();
  final id = prefs.getInt('userId');
  if (id == null || id == 0) throw Exception('로그인이 필요합니다.');
  final response = await AuthenticatedHttpClient.get(
    Uri.parse('$baseUrl/api/applicants/by-client/$id?includeCanceled=1'),
  ).timeout(const Duration(seconds: 10));
  if (response.statusCode != 200) throw Exception('지원자 조회 실패');
  return (jsonDecode(response.body)['jobs'] as List)
      .map((j) => JobApplicantGroup.fromJson(j))
      .toList();
}

enum _Turn {
  reply('답장할 사람', '지원하고 사장님 답을 기다려요. 누르면 채팅이 열려요.'),
  decide('뽑을 사람', '마음에 드는 분께 [제안]을 보내요. 수락하면 근무표에 들어가요.'),
  wait('제안 보낸 사람', '알바생이 수락하면 근무 칸에 들어가요.');

  final String title, hint;
  const _Turn(this.title, this.hint);
}

class _Person {
  final List<_Entry> entries;
  final _Entry target;
  _Person(this.entries, this.target);
  String get jobs => entries.map((e) => e.$2.jobTitle).join(' · ');
}

class _Turns {
  final people = <int, List<_Entry>>{};
  final sections = {for (final t in _Turn.values) t: <_Person>[]};
  final foldedReply = <_Person>[]; // 접어 둔 답장 — 숫자·배지에 안 센다
  final confirmed = <int>{}, worked = <int>{};
  int get mine =>
      sections[_Turn.reply]!.length + sections[_Turn.decide]!.length;

  final bool single; // 공고 하나를 골라 보는 중 — 빈 화면 말이 달라진다
  _Turns(
    List<JobApplicantGroup> groups, {
    Set<_MessageKey> answered = const {},
    Set<String> folded = const {},
    this.single = false,
  }) {
    for (final group in groups) {
      for (final a in group.activeApplicants) {
        (people[a.workerId] ??= []).add((a, group));
        if (a.stage == 'confirmed') confirmed.add(a.workerId);
        if (a.stage == 'completed') worked.add(a.workerId);
      }
    }
    for (final entries in people.values) {
      entries.sort((a, b) => b.$1.appliedAt.compareTo(a.$1.appliedAt));
      // 같은 단계에서는 최근 지원을 쓴다. 답장 내용과 보낼 방은 항상 한 쌍이다.
      for (final turn in _Turn.values) {
        final target =
            entries
                .where(
                  (e) => switch (turn) {
                    _Turn.reply =>
                      e.$1.needsReply && !answered.contains(_messageKey(e)),
                    _Turn.decide =>
                      e.$1.stage == 'pending' && e.$2.jobStatus == 'active',
                    _Turn.wait => e.$1.stage == 'proposed',
                  },
                )
                .firstOrNull;
        if (target == null) continue;
        if (turn == _Turn.reply && folded.contains(_foldKey(target))) {
          foldedReply.add(_Person(entries, target));
          break;
        }
        sections[turn]!.add(_Person(entries, target));
        break;
      }
    }
    sections[_Turn.reply]!.sort((a, b) {
      final x = a.target.$1.lastSentAt, y = b.target.$1.lastSentAt;
      return x == null
          ? (y == null ? 0 : 1)
          : y == null
          ? -1
          : x.compareTo(y);
    });
  }
}

/// 지원자 빈 화면 버튼의 대상 공고: 하나 보는 중이면 그 공고, 모든 공고면 모집 중·지원 0명 중 가장 최근(id 큰 것).
/// 고른 공고가 있으면 전체 공고 목록에 실제로 있을 때만 그 공고. 없으면 null(다른 공고로 바꾸지 않는다).
int? pickEmptyJobId(List<JobApplicantGroup> groups, int? selectedId) {
  if (selectedId != null) {
    return groups.any((g) => g.jobId == selectedId) ? selectedId : null;
  }
  final ids = [
    for (final g in groups)
      if (g.jobStatus == 'active' && g.activeApplicants.isEmpty) g.jobId,
  ];
  return ids.isEmpty ? null : ids.reduce(max);
}

/// 빈 화면 주 버튼 말. 공고 없음 → 공고 올리기, 아직 못 읽음/쓸 일 없음(action null) → 버튼 없음.
/// noJobs: null = 목록을 아직 못 읽음(읽는 중·실패) → 모르면 버튼 없음.
String? emptyButtonLabel({required bool? noJobs, InstantAction? action}) =>
    noJobs == null
        ? null
        : noJobs
        ? '공고 올리기'
        : switch (action) {
          InstantAction.publishNow => '지금 공개',
          InstantAction.raise => '맨 위로 올리기',
          null => null,
        };

/// 빈 화면 설명 — 버튼이 하는 일과 같은 말만 쓴다.
String emptyBody({required bool? noJobs, InstantAction? action}) {
  const ask = '전에 함께 일한 분께 먼저 물어볼 수도 있어요.';
  if (noJobs == null) return '';
  if (noJobs) return '공고를 올리면 여기서 지원자를 보고 채팅할 수 있어요. 먼저 업종을 골라 보세요.';
  return switch (action) {
    InstantAction.publishNow => '지금 공개하면 바로 보여요.\n$ask',
    InstantAction.raise => '맨 위로 올리면 목록 위쪽에 보여요.\n$ask',
    null => ask,
  };
}

class _TurnBoard extends StatefulWidget {
  final _Turns turns;
  final Future<void> Function() onRefresh;
  final VoidCallback? onWork;
  final VoidCallback onRegulars;
  // 빈 화면 단일 버튼: label이 null이면 버튼 없음(쓸 수 있는 일이 없는 공고)
  final String? publishLabel;
  final VoidCallback? onPublish;
  final bool showRegulars;
  final String emptyText;
  final ValueChanged<_Entry> onChat, onMenu;
  final void Function(_Entry, bool fold)? onFold;
  final ValueChanged<_Person> onOffer;
  final Future<DateTime?> Function(ApplicantModel) proposalTime;
  const _TurnBoard({
    required this.turns,
    required this.onRefresh,
    this.onWork,
    required this.onRegulars,
    this.publishLabel,
    this.onPublish,
    this.showRegulars = true,
    this.emptyText = '',
    required this.onChat,
    required this.onMenu,
    required this.onOffer,
    required this.proposalTime,
    this.onFold,
  });
  @override
  State<_TurnBoard> createState() => _TurnBoardState();
}

// 12-08 대표 승인 시안(design/2026-12-08-applicants): 위 큰 숫자 칸·접기·카드 안 빠른 답장을 없애고
// 탭 셋(답장할·뽑을·제안 보낸) + 한 사람 한 줄. 줄을 누르면 답장=채팅, 뽑을 사람=정보 시트
class _TurnBoardState extends State<_TurnBoard> {
  _Turn? picked;
  bool showFolded = false;

  _Turn get tab =>
      picked ??
      _Turn.values.firstWhere(
        (t) => widget.turns.sections[t]!.isNotEmpty,
        orElse: () => _Turn.reply,
      );

  @override
  Widget build(BuildContext context) {
    final data = widget.turns;
    final rows = data.sections[tab]!;
    // 전체 보기에서는 이 단계의 첫 공고 한 곳만 조회한다. 다른 공고는 공고 필터로 접근한다.
    final job = tab == _Turn.wait ? null : rows.map((p) => p.target.$2).where(_showInterview).firstOrNull;
    return Column(
      children: [
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            color: AppColors.bgCard,
            border: Border(bottom: BorderSide(color: AppColors.borderSub)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [for (final t in _Turn.values) tabLabel(t)]),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.onRefresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              children: [
                if (data.people.isEmpty)
                  AppCard(
                    title: data.single ? '이 공고엔 아직 지원자가 없어요' : '아직 지원자가 없어요',
                    children: [
                      Text(
                        widget.emptyText,
                        style: AppTextStyles.body2,
                      ),
                      const SizedBox(height: 12),
                      if (widget.publishLabel != null) ...[
                        AppPrimaryButton(
                          label: widget.publishLabel!,
                          onPressed: widget.onPublish,
                          height: 46,
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (widget.showRegulars)
                        AppGrayButton(
                          label: '전에 일한 분께 묻기',
                          onPressed: widget.onRegulars,
                        ),
                    ],
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                    child: Text(tab.hint, style: AppTextStyles.body2),
                  ),
                  if (job != null)
                    ApplicantInterviewPanel(
                      key: ValueKey(job), group: job, onRefresh: widget.onRefresh,
                      onChat: (a) => widget.onChat((a, job)),
                    ),
                  AppCard(
                    padding: const EdgeInsets.fromLTRB(16, 2, 12, 2),
                    children: [
                      if (rows.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            '${tab.title}이 없어요 · 새 지원자가 오면 알려 드려요',
                            textAlign: TextAlign.center,
                            style: AppTextStyles.body2,
                          ),
                        ),
                      for (var i = 0; i < rows.length; i++)
                        row(rows[i], divider: i > 0),
                    ],
                  ),
                  if (tab == _Turn.reply && data.foldedReply.isNotEmpty) ...[
                    InkWell(
                      onTap: () => setState(() => showFolded = !showFolded),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
                        child: Row(
                          children: [
                            Text('접어 둔 ${data.foldedReply.length}명', style: AppTextStyles.body2),
                            Icon(showFolded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                                size: 20, color: AppColors.textSecondary),
                          ],
                        ),
                      ),
                    ),
                    if (showFolded)
                      AppCard(
                        padding: const EdgeInsets.fromLTRB(16, 2, 12, 2),
                        children: [
                          for (var i = 0; i < data.foldedReply.length; i++)
                            row(data.foldedReply[i], divider: i > 0, folded: true),
                        ],
                      ),
                  ],
                ],
                if (widget.onWork != null)
                AppCard(
                  padding: const EdgeInsets.fromLTRB(16, 2, 12, 2),
                  children: [
                    AppRow(
                      title:
                          '확정 ${data.confirmed.length}명 · 함께 일한 ${data.worked.length}명',
                      subtitle: '뽑은 다음은 근무 칸에서 봐요',
                      chevron: true,
                      onTap: widget.onWork,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget tabLabel(_Turn t) {
    final on = t == tab;
    final n = widget.turns.sections[t]!.length;
    return InkWell(
      onTap: () => setState(() => picked = t),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
        margin: const EdgeInsets.only(right: 6),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: on ? AppColors.textPrimary : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text.rich(
          TextSpan(
            text: t.title,
            children: [
              TextSpan(
                text: ' $n',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: t == _Turn.reply && n > 0 ? AppColors.error : null,
                ),
              ),
            ],
          ),
          style: TextStyle(
            fontSize: 14,
            fontWeight: on ? FontWeight.w700 : FontWeight.w500,
            color: on ? AppColors.textPrimary : AppColors.textTertiary,
          ),
        ),
      ),
    );
  }

  /// 공고 하나 + 여러 개면 '외 N개'(이름 아래 공고 제목이 줄줄이 꺾이던 것)
  String jobText(_Person p) {
    final titles = {for (final e in p.entries) e.$2.jobTitle};
    final first = p.target.$2.jobTitle;
    return titles.length > 1 ? '$first 외 ${titles.length - 1}개' : first;
  }

  String? factLine(ApplicantModel a) {
    final f = a.facts;
    if (f == null) return null;
    dynamic field(String key, String name) =>
        f[key] is Map ? f[key][name] : null;
    final km = double.tryParse('${field('distance_km', 'value')}');
    final total = int.tryParse('${field('attendance', 'total')}');
    final attended = int.tryParse('${field('attendance', 'attended')}');
    final parts = [
      if (km != null) '${km.toStringAsFixed(1)}km',
      if (total == 0) '첫 근무',
      if (total != null && total > 0 && attended != null)
        '지난 출근 $attended/$total',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  Widget row(_Person person, {bool divider = false, bool folded = false}) {
    final a = person.target.$1;
    final Widget trailing;
    switch (tab) {
      case _Turn.reply:
        final minutes =
            a.lastSentAt == null
                ? null
                : max(0, DateTime.now().difference(a.lastSentAt!).inMinutes);
        final chip = minutes == null || folded
            ? null
            : AppStatusChip(
                minutes >= 60 ? '${minutes ~/ 60}시간째' : '$minutes분째',
                tone: minutes >= 30 ? AppTone.orange : AppTone.gray,
              );
        trailing = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (chip != null) chip,
            if (widget.onFold != null)
              InkWell(
                onTap: () => widget.onFold!(person.target, !folded),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 0, 4),
                  child: Text(folded ? '펴기' : '접기', style: KitText.meta),
                ),
              ),
          ],
        );
      case _Turn.decide:
        trailing = SizedBox(
          width: 64,
          child: AppPrimaryButton(
            label: '제안',
            height: 36,
            onPressed: () => widget.onOffer(person),
          ),
        );
      case _Turn.wait:
        trailing = FutureBuilder<DateTime?>(
          future: widget.proposalTime(a),
          initialData: a.proposedAt,
          builder: (_, snap) {
            final h =
                snap.data == null
                    ? null
                    : DateTime.now().difference(snap.data!).inHours;
            return AppStatusChip(
              h == null
                  ? '제안 보냄'
                  : h <= 0
                  ? '방금 제안'
                  : '제안 $h시간 전',
            );
          },
        );
    }
    return InkWell(
      key: ValueKey('applicant-${a.workerId}'),
      onTap:
          () =>
              tab == _Turn.decide
                  ? openDecide(person)
                  : widget.onChat(person.target),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration:
            divider
                ? const BoxDecoration(
                  border: Border(top: BorderSide(color: AppColors.borderSub)),
                )
                : null,
        child: Row(
          children: [
            AppPersonAvatar(a.workerName, id: a.workerId, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      text: a.workerName,
                      style: KitText.name,
                      children: [
                        if (a.age > 0)
                          TextSpan(
                            text: '  ${a.age}세',
                            style: AppTextStyles.body2,
                          ),
                      ],
                    ),
                  ),
                  Text(
                    jobText(person),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KitText.meta,
                  ),
                  if (tab == _Turn.reply && (a.lastMessage ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        a.lastMessage!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body2.copyWith(
                          color: AppColors.textBody,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  // 사장님이 먼저 보는 사실 한 줄(12-12 이력서): 요일·경력·기간·보건증 — 모든 칸에서
                  ApplicantFactsLine(a.facts),
                  // AI 전화 면접 결과(12-15) — 누르면 답 전체·고치기
                  for (final e in person.entries)
                    if (PhoneInterviewLine.has(e.$1.call)) PhoneInterviewLine(e.$1.call!, onChanged: () => widget.onRefresh()),
                  // 알약에 없는 것 한 줄(12-14, 서버 facts.line): 우리 가게 근무·노쇼·취소·거리·시간대. 없으면 안 그린다
                  if (a.facts?['line'] case final String line)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KitText.meta,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing,
          ],
        ),
      ),
    );
  }

  Future<void> openDecide(_Person person) async {
    final a = person.target.$1;
    final facts = factLine(a);
    final go = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder:
          (ctx) => AppSheetFrame(
            title: a.age > 0 ? '${a.workerName} · ${a.age}세' : a.workerName,
            subtitle: {
              for (final e in person.entries) e.$2.jobTitle,
            }.join('\n'),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                if (applicantFactPills(a.facts).isNotEmpty)
                  ApplicantFactsLine(a.facts),
                if (facts != null) Text(facts, style: AppTextStyles.body1),
                for (final e in person.entries)
                  if (PhoneInterviewLine.has(e.$1.call)) PhoneInterviewLine(e.$1.call!),
                if (a.aiSummary?.trim().isNotEmpty == true)
                  Text(
                    '아리가 먼저 물어봤어요 · ${a.aiSummary}',
                    style: AppTextStyles.body2,
                  ),
                AppTextLink(
                  '프로필·전화 더 보기',
                  gray: true,
                  onPressed: () => Navigator.pop(ctx, 'menu'),
                ),
              ],
            ),
            bottom: AppSheetFrame.actions(
              cancelLabel: '채팅 보기',
              onCancel: () => Navigator.pop(ctx, 'chat'),
              confirmLabel: '채용 제안하기',
              onConfirm: () => Navigator.pop(ctx, 'offer'),
            ),
          ),
    );
    if (!mounted) return;
    if (go == 'offer') widget.onOffer(person);
    if (go == 'chat') widget.onChat(person.target);
    if (go == 'menu') widget.onMenu(person.target);
  }
}
