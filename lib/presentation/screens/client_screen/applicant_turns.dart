part of 'applicant_management_screen.dart';

typedef _Entry = (ApplicantModel, JobApplicantGroup);
/// 일부러 안 읽고 접어 둔 답장(12-16 대표). 그 사람이 새 메시지를 보내면 키가 바뀌어 다시 '답장할 사람'으로 올라온다
String _foldKey(_Entry e) => '${e.$2.jobId}:${e.$1.workerId}:${e.$1.lastSentAt?.toIso8601String()}';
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

/// 지원자 탭에서 고르는 보기. 한 줄 = 지원 한 건 — 같은 사람이 두 공고에 지원하면 두 줄이다(12-25 시안).
enum ApplicantFilter {
  fresh('새 지원', '새 지원이 없어요'),
  reply('답장 필요', '답장을 기다리는 지원이 없어요'),
  wait('제안 답변 대기', '답을 기다리는 제안이 없어요'),
  confirmed('근무 확정', '근무가 확정된 지원이 없어요'),
  all('전체', '아직 지원자가 없어요');

  final String title, empty;
  const ApplicantFilter(this.title, this.empty);
}

bool _matches(_Entry e, ApplicantFilter f) {
  final (a, g) = e;
  if (a.isCanceled) return f == ApplicantFilter.all;
  return switch (f) {
    // 모집 중인 공고에서 아직 제안하지 않은 지원
    ApplicantFilter.fresh => a.stage == 'pending' && g.jobStatus == 'active',
    ApplicantFilter.reply => a.needsReply,
    // 여러 날 가운데 일부만 수락한 사람도 남은 날의 답을 기다리는 중이다
    ApplicantFilter.wait => a.stage == 'proposed' || a.partlyConfirmed,
    ApplicantFilter.confirmed => a.stage == 'confirmed',
    ApplicantFilter.all => true,
  };
}

/// 홈·하단 배지·지원자 탭이 같은 숫자를 쓰도록 세는 곳은 여기 하나다.
int newApplicationCount(Iterable<JobApplicantGroup> groups) => [
  for (final g in groups)
    for (final a in g.applicants)
      if (_matches((a, g), ApplicantFilter.fresh)) a,
].length;

class _Applications {
  final List<JobApplicantGroup> groups;
  final Set<String> folded;
  final bool single; // 공고 하나를 골라 보는 중 — 빈 화면 말이 달라진다
  _Applications(this.groups, {this.folded = const {}, this.single = false});

  Iterable<_Entry> get _entries => [
    for (final g in groups)
      for (final a in g.applicants) (a, g),
  ];
  bool get isEmpty => !_entries.any((e) => !e.$1.isCanceled);

  List<_Entry> of(ApplicantFilter f) {
    final out = _entries
        .where((e) => _matches(e, f) && (f != ApplicantFilter.reply || !folded.contains(_foldKey(e))))
        .toList();
    out.sort(switch (f) {
      // 오래 기다린 사람이 먼저
      ApplicantFilter.reply => (a, b) => (a.$1.lastSentAt ?? DateTime(9999)).compareTo(b.$1.lastSentAt ?? DateTime(9999)),
      _ => (a, b) {
        if (a.$1.isCanceled != b.$1.isCanceled) return a.$1.isCanceled ? 1 : -1;
        return b.$1.appliedAt.compareTo(a.$1.appliedAt);
      },
    });
    return out;
  }

  List<_Entry> get foldedReply =>
      _entries.where((e) => _matches(e, ApplicantFilter.reply) && folded.contains(_foldKey(e))).toList();

  int people(String stage) => {
    for (final e in _entries)
      if (e.$1.stage == stage) e.$1.workerId,
  }.length;

  /// 고르지 않았을 때 — 사람이 있는데 빈 목록부터 보이지 않게
  ApplicantFilter get first => const [ApplicantFilter.fresh, ApplicantFilter.reply].firstWhere(
    (f) => of(f).isNotEmpty,
    orElse: () => ApplicantFilter.all,
  );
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

class _ApplicationBoard extends StatefulWidget {
  final _Applications data;
  final ApplicantFilter? picked;
  /// 부족한 날 하나를 골라 온 길 — 그날 제안하지 않은 지원자와 [제안하기]만
  final String? day;
  final VoidCallback onDay;
  final ValueChanged<_Entry> onOffer;
  final ValueChanged<ApplicantFilter> onPick;
  final Future<void> Function() onRefresh;
  final VoidCallback? onWork;
  final VoidCallback onRegulars, onPickJob;
  final String jobLabel;
  // 빈 화면 단일 버튼: label이 null이면 버튼 없음(쓸 수 있는 일이 없는 공고)
  final String? publishLabel;
  final VoidCallback? onPublish;
  final bool showRegulars;
  final String emptyText;
  final ValueChanged<_Entry> onChat, onPhone, onOpen;
  final bool Function(ApplicantModel) phoneLoading;
  final void Function(_Entry, bool fold) onFold;
  final Future<DateTime?> Function(ApplicantModel) proposalTime;
  const _ApplicationBoard({
    required this.data,
    required this.picked,
    this.day,
    required this.onDay,
    required this.onOffer,
    required this.onPick,
    required this.onRefresh,
    this.onWork,
    required this.onRegulars,
    required this.onPickJob,
    required this.jobLabel,
    this.publishLabel,
    this.onPublish,
    this.showRegulars = true,
    this.emptyText = '',
    required this.onChat,
    required this.onPhone,
    required this.onOpen,
    required this.phoneLoading,
    required this.onFold,
    required this.proposalTime,
  });
  @override
  State<_ApplicationBoard> createState() => _ApplicationBoardState();
}

class _ApplicationBoardState extends State<_ApplicationBoard> {
  bool showFolded = false;
  int? _interviewJobId;

  Future<void> _pickInterview(List<JobApplicantGroup> jobs, int current) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => AppSheetFrame(
        title: '어느 공고의 전화 면접을 볼까요?',
        bodyPadding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
        body: Column(
          children: [
            for (final g in jobs)
              ListTile(
                title: Text(g.jobTitle),
                subtitle: Text([
                  if (g.locationCity?.isNotEmpty == true) g.locationCity!,
                  if (_jobDays(g) case final days?) days,
                  '공고 ${g.jobId}',
                ].join(' · ')),
                trailing: g.jobId == current ? const Icon(Icons.check, color: AppColors.primary) : null,
                onTap: () => Navigator.pop(ctx, g.jobId),
              ),
          ],
        ),
      ),
    );
    if (mounted && picked != null) setState(() => _interviewJobId = picked);
  }

  Future<void> _pickFilter(ApplicantFilter now) async {
    final v = await showModalBottomSheet<ApplicantFilter>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => AppSheetFrame(
        title: '어떤 지원을 볼까요?',
        bodyPadding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
        body: Column(
          children: [
            for (final f in ApplicantFilter.values)
              AppSheetTile(
                title: '${f.title} ${widget.data.of(f).length}건',
                selected: f == now,
                onTap: () => Navigator.pop(ctx, f),
              ),
          ],
        ),
      ),
    );
    if (v != null) widget.onPick(v);
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final filter = widget.picked ?? data.first;
    final day = widget.day;
    final rows = day == null ? data.of(filter) : data.of(ApplicantFilter.all).where((e) => e.$1.canOfferOn(day)).toList();
    final waiting = data.of(ApplicantFilter.reply).length;
    final folded = filter == ApplicantFilter.reply ? data.foldedReply : const <_Entry>[];
    // 공고를 바꿔도 잔여량은 고른 한 곳만 조회한다. 선택 자체로는 전화하지 않는다.
    final interviews = day != null || filter == ApplicantFilter.wait || filter == ApplicantFilter.confirmed
        ? <JobApplicantGroup>[]
        : rows.map((e) => e.$2).toSet().where(_showInterview).toList();
    final job = interviews.where((g) => g.jobId == _interviewJobId).firstOrNull ?? interviews.firstOrNull;
    final tight = MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1) < 330;
    final jobPick = _PickButton(widget.jobLabel, onTap: widget.onPickJob);
    return Column(
      children: [
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            color: AppColors.bgCard,
            border: Border(bottom: BorderSide(color: AppColors.borderSub)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          // 좁거나 글씨가 크면 위아래로 — 한 줄이면 '전체 …'처럼 잘려 무엇을 고르는지 모른다
          child: Flex(
            direction: tight ? Axis.vertical : Axis.horizontal,
            mainAxisSize: tight ? MainAxisSize.min : MainAxisSize.max,
            crossAxisAlignment: tight ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            children: [
              if (tight) jobPick else Flexible(child: jobPick),
              const SizedBox(width: 8, height: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: (MediaQuery.sizeOf(context).width - 48) * (tight ? 1 : .65)),
                child: _PickButton(day != null ? '${shortDay(day)}만' : '${filter.title} ${rows.length}건', onTap: day != null ? widget.onDay : () => _pickFilter(filter)),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.onRefresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 96), // 떠 있는 아리가 마지막 버튼을 덮지 않게
              children: [
                if (data.isEmpty) ...[
                  const SizedBox(height: 28),
                  Text(data.single ? '이 공고엔 아직 지원자가 없어요' : '아직 지원자가 없어요', style: AppTextStyles.h2),
                  const SizedBox(height: 6),
                  Text(widget.emptyText, style: AppTextStyles.body1.copyWith(color: AppColors.textBody)),
                  const SizedBox(height: 20),
                  if (widget.publishLabel != null) ...[
                    AppPrimaryButton(label: widget.publishLabel!, onPressed: widget.onPublish),
                    const SizedBox(height: 8),
                  ],
                  if (widget.showRegulars)
                    AppGrayButton(label: '전에 일한 분께 묻기', height: 48, onPressed: widget.onRegulars),
                ] else ...[
                  if (day != null) _dayHead(day, rows.length),
                  if (day == null && filter != ApplicantFilter.reply && waiting > 0)
                    AppRow(
                      leading: const Icon(Icons.schedule_rounded, size: 20, color: AppColors.warningText),
                      title: '답장을 기다리는 지원 $waiting건',
                      chevron: true,
                      onTap: () => widget.onPick(ApplicantFilter.reply),
                    ),
                  if (job != null && interviews.length > 1)
                    AppRow(
                      leading: const Icon(Icons.phone_outlined, size: 20, color: AppColors.primary),
                      title: '전화 면접 공고 선택 · ${interviews.length}건',
                      chevron: true,
                      onTap: () => _pickInterview(interviews, job.jobId),
                    ),
                  if (job != null)
                    ApplicantInterviewPanel(
                      key: ValueKey(job), group: job, onRefresh: widget.onRefresh,
                      onChat: (a) => widget.onChat((a, job)),
                    ),
                  if (rows.isEmpty && day == null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Column(
                        children: [
                          Text(filter.empty,
                              textAlign: TextAlign.center, style: AppTextStyles.body1.copyWith(color: AppColors.textBody)),
                          AppTextLink('전체 지원 보기', onPressed: () => widget.onPick(ApplicantFilter.all)),
                        ],
                      ),
                    ),
                  for (final (i, e) in rows.indexed) _row(e, divider: i > 0, foldable: filter == ApplicantFilter.reply),
                  if (folded.isNotEmpty) ...[
                    InkWell(
                      onTap: () => setState(() => showFolded = !showFolded),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(
                          children: [
                            Text('접어 둔 ${folded.length}건', style: AppTextStyles.body2),
                            Icon(showFolded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                                size: 20, color: AppColors.textSecondary),
                          ],
                        ),
                      ),
                    ),
                    if (showFolded)
                      for (final (i, e) in folded.indexed) _row(e, divider: i > 0, foldable: true, folded: true),
                  ],
                ],
                if (widget.onWork != null)
                  AppRow(
                    divider: true,
                    title: '확정 ${data.people('confirmed')}명 · 함께 일한 ${data.people('completed')}명',
                    subtitle: '확정된 일정은 근무에서 봐요',
                    chevron: true,
                    onTap: widget.onWork,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _dayHead(String day, int n) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 16, 0, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(keepWords(n == 0 ? '${shortDay(day)}에 새로 제안할 지원자가 없어요' : '${shortDay(day)}에 제안할 수 있는 지원 $n건'), style: AppTextStyles.h3),
        const SizedBox(height: 4),
        Text(keepWords(n == 0 ? '지원자 모두에게 이미 제안했거나 확정된 날이에요.' : '이날 되는지는 아직 몰라요. 제안을 보내면 답이 와요.'), style: AppTextStyles.body2),
        AppTextLink('이 공고 지원자 모두 보기', onPressed: widget.onDay),
      ],
    ),
  );

  Widget? _status(ApplicantModel a) {
    if (a.partlyConfirmed) return const AppStatusChip('일부 확정 · 답변 대기');
    return switch (a.stage) {
      'proposed' => FutureBuilder<DateTime?>(
        future: widget.proposalTime(a),
        initialData: a.proposedAt,
        builder: (_, snap) {
          final h = snap.data == null ? null : DateTime.now().difference(snap.data!).inHours;
          return AppStatusChip(h == null ? '제안 보냄' : h <= 0 ? '방금 제안' : '제안 $h시간 전');
        },
      ),
      'confirmed' => const AppStatusChip('근무 확정', tone: AppTone.green),
      'completed' => const AppStatusChip('근무 완료'),
      // 기록에 남은 상태만 — 출근 기록이 없다고 노쇼로 적지 않는다(서버가 노쇼로 확정한 건만)
      'no_show' => const AppStatusChip('노쇼 기록'),
      'canceled' => const AppStatusChip('지원 취소'),
      _ => null,
    };
  }

  Widget _row(_Entry e, {required bool divider, required bool foldable, bool folded = false}) {
    final (a, g) = e;
    final canceled = a.isCanceled;
    final minutes = a.needsReply && a.lastSentAt != null
        ? max(0, DateTime.now().difference(a.lastSentAt!).inMinutes)
        : null;
    final status = _status(a);
    final when = _jobDays(g);
    final mq = MediaQuery.of(context);
    // 좁거나 글씨가 크면 버튼을 줄 전체 폭으로 — 사진 옆 폭에서는 글자가 잘린다
    final tight = mq.size.width < 360 || mq.textScaler.scale(10) > 11.5;
    final hasPhone = a.workerPhoneMasked.isNotEmpty;
    final day = widget.day;
    final days = dayStatusLine(a.workDays, isWorker: false, many: g.endDate != null && g.startDate != g.endDate);
    final buttons = canceled
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                Expanded(
                  flex: 6,
                  child: day != null
                      ? AppGrayButton(label: '채팅', height: 48, onPressed: () => widget.onChat(e))
                      : hasPhone
                      ? AppGrayButton(
                          label: widget.phoneLoading(a) ? '확인 중' : '전화번호 보기',
                          icon: tight ? null : Icons.phone_outlined,
                          height: 48,
                          onPressed: widget.phoneLoading(a) ? null : () => widget.onPhone(e),
                        )
                      : const Center(child: Text('번호 미등록', style: AppTextStyles.body2)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 5,
                  child: AppGrayButton(
                    label: day != null ? '이날 제안' : a.needsReply ? '답장하기' : '채팅',
                    icon: tight || day != null ? null : Icons.chat_bubble_outline_rounded,
                    height: 48,
                    tint: true,
                    onPressed: () => day != null ? widget.onOffer(e) : widget.onChat(e),
                  ),
                ),
              ],
            ),
          );
    return Container(
      key: ValueKey('application-${a.applicationId}'),
      decoration: divider
          ? const BoxDecoration(border: Border(top: BorderSide(color: AppColors.borderSub)))
          : null,
      child: InkWell(
        onTap: canceled ? null : () => widget.onOpen(e),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ApplicantPhoto(a),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  text: a.workerName,
                                  children: [
                                    if (a.age > 0) TextSpan(text: '  ${a.age}세', style: AppTextStyles.body2),
                                    if (!canceled)
                                      const WidgetSpan(
                                        alignment: PlaceholderAlignment.middle,
                                        child: Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textTertiary),
                                      ),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.h3.copyWith(
                                    fontSize: AppFontSize.buttonLg,
                                    color: canceled ? AppColors.textSecondary : AppColors.textPrimary),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(_ago(a.appliedAt), style: AppTextStyles.body2),
                          ],
                        ),
                        Text.rich(
                          TextSpan(
                            text: g.jobTitle,
                            style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textBody),
                            children: [
                              if (when != null)
                                TextSpan(text: ' · $when', style: const TextStyle(fontWeight: FontWeight.w400)),
                            ],
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body2,
                        ),
                        if (status != null) Padding(padding: const EdgeInsets.only(top: 6), child: status),
                        if (days != null) Text(keepWords(days), style: AppTextStyles.body2.copyWith(color: AppColors.textBody)),
                        if (a.needsReply && (a.lastMessage ?? '').isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(a.lastMessage!, maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.body1.copyWith(height: 1.4)),
                          ),
                        if (minutes != null && !folded)
                          Text(
                            '${minutes >= 60 ? '${minutes ~/ 60}시간' : '$minutes분'}째 답장을 기다려요',
                            style: AppTextStyles.body2.copyWith(
                                color: minutes >= 30 ? AppColors.warningText : AppColors.textSecondary,
                                fontWeight: FontWeight.w500),
                          ),
                        if (!canceled) ...[
                          // 고르기 전에 보는 사실: 요일·경력·기간·보건증
                          ApplicantFactsLine(a.facts),
                          // AI 전화 면접 결과 — 누르면 답 전체·고치기
                          if (PhoneInterviewLine.has(a.call)) PhoneInterviewLine(a.call!, onChanged: () => widget.onRefresh()),
                          if (a.facts?['line'] case final String line)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(line, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.body2),
                            ),
                        ],
                        if (buttons != null && !tight) buttons,
                      ],
                    ),
                  ),
                ],
              ),
              if (buttons != null && tight) buttons,
              if (foldable)
                Align(
                  alignment: Alignment.centerRight,
                  child: AppTextLink(folded ? '다시 꺼내기' : '나중에 볼게요', gray: true,
                      onPressed: () => widget.onFold(e, !folded)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _ago(DateTime t) {
  if (t.millisecondsSinceEpoch == 0) return ''; // 서버가 시각을 안 준 지원
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return '방금 전';
  if (d.inMinutes < 60) return '${d.inMinutes}분 전';
  if (d.inHours < 24) return '${d.inHours}시간 전';
  if (d.inDays < 7) return '${d.inDays}일 전';
  return '${t.month}월 ${t.day}일';
}

DateTime? _ymd(String? v) => v == null || v.length < 10 ? null : DateTime.tryParse(v.substring(0, 10));

/// 공고에 적힌 근무 날짜 — 지원자가 '할 수 있다'고 답한 날짜가 아니다
String? _jobDays(JobApplicantGroup g) =>
    g.postingDays?.shortLabel ?? formatWorkDays(_ymd(g.startDate), _ymd(g.endDate), g.weekdays);

class _PickButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _PickButton(this.label, {required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Material(
      color: AppColors.bgMuted,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600)),
                ),
                const SizedBox(width: 2),
                const Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: AppColors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _ApplicantPhoto extends StatelessWidget {
  final ApplicantModel a;
  const _ApplicantPhoto(this.a);

  @override
  Widget build(BuildContext context) {
    final url = a.profileImageUrl ?? '';
    const empty = Icon(Icons.person_rounded, size: 30, color: AppColors.textTertiary);
    return ExcludeSemantics(
      child: Opacity(
        opacity: a.isCanceled ? 0.45 : 1,
        child: ClipOval(
          child: Container(
            width: 48,
            height: 48,
            color: AppColors.bgMuted,
            child: url.isEmpty
                ? empty
                : Image.network(url, fit: BoxFit.cover, cacheWidth: 144, errorBuilder: (_, __, ___) => empty),
          ),
        ),
      ),
    );
  }
}

/// 지원자 한 명을 눌렀을 때 — 고르는 데 필요한 사실과 다음 행동 하나
Future<String?> _showApplication(BuildContext context, _Entry e, {required bool canOffer}) {
  final (a, g) = e;
  final facts = _factLine(a);
  final when = _jobDays(g);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => AppSheetFrame(
      title: a.age > 0 ? '${a.workerName} · ${a.age}세' : a.workerName,
      subtitle: [g.jobTitle, if (when != null) when].join(' · '),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          if (applicantFactPills(a.facts).isNotEmpty) ApplicantFactsLine(a.facts),
          if (facts != null) Text(facts, style: AppTextStyles.body1),
          if (PhoneInterviewLine.has(a.call)) PhoneInterviewLine(a.call!),
          if (a.aiSummary?.trim().isNotEmpty == true)
            Text('아리가 먼저 물어봤어요 · ${a.aiSummary}', style: AppTextStyles.body2),
          AppRow(title: '프로필 보기', chevron: true, onTap: () => Navigator.pop(ctx, 'profile')),
          AppRow(title: '더 보기', divider: true, chevron: true, onTap: () => Navigator.pop(ctx, 'menu')),
        ],
      ),
      bottom: canOffer
          ? AppSheetFrame.actions(
              cancelLabel: '채팅 보기',
              onCancel: () => Navigator.pop(ctx, 'chat'),
              confirmLabel: '채용 제안하기',
              onConfirm: () => Navigator.pop(ctx, 'offer'),
            )
          : AppPrimaryButton(label: '채팅 보기', onPressed: () => Navigator.pop(ctx, 'chat')),
    ),
  );
}

String? _factLine(ApplicantModel a) {
  final f = a.facts;
  if (f == null) return null;
  dynamic field(String key, String name) => f[key] is Map ? f[key][name] : null;
  final km = double.tryParse('${field('distance_km', 'value')}');
  final total = int.tryParse('${field('attendance', 'total')}');
  final attended = int.tryParse('${field('attendance', 'attended')}');
  final parts = [
    if (km != null) '${km.toStringAsFixed(1)}km',
    if (total == 0) '첫 근무',
    if (total != null && total > 0 && attended != null) '지난 출근 $attended/$total',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}
