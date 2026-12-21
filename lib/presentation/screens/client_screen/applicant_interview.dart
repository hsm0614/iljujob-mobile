part of 'applicant_management_screen.dart';

// 개별 면접은 실제 지원자의 기존 채팅방에서만 요청한다. 최종 자격과 잔여량은 서버에서 다시 확인한다.
bool _candidate(ApplicantModel a) {
  if (a.stage != 'pending' ||
      (a.chatRoomId ?? 0) <= 0 ||
      a.lastSenderType == 'client' ||
      a.proposedAt != null) {
    return false;
  }
  final call = a.call;
  return call == null ||
      (call['call_status'] == 'skipped' &&
          const {'ai_disabled', 'canceled'}.contains(call['call_reason']) &&
          call['call_attempts'] == 0 &&
          call['call_chat_at'] == null);
}

bool _hasAnswer(ApplicantModel a) =>
    const {'done', 'partial'}.contains(a.call?['call_status']) &&
    (a.call?['call_summary']?.toString().trim().isNotEmpty == true ||
        (a.call?['call_answers'] is List &&
            (a.call!['call_answers'] as List).isNotEmpty));

bool _showInterview(JobApplicantGroup group) =>
    group.phoneInterviewAvailable &&
    group.jobStatus == 'active' &&
    group.activeApplicants.any(
      (a) =>
          a.stage == 'pending' &&
          (_candidate(a) ||
              _hasAnswer(a) ||
              const {'no_answer', 'machine'}.contains(a.call?['call_status'])),
    );

class ApplicantInterviewPanel extends StatefulWidget {
  const ApplicantInterviewPanel({
    super.key,
    this.nowKst = kstNow,
    required this.group,
    required this.onRefresh,
    required this.onChat,
  });
  final DateTime Function() nowKst;
  final JobApplicantGroup group;
  final Future<void> Function() onRefresh;
  final ValueChanged<ApplicantModel> onChat;
  @override
  State<ApplicantInterviewPanel> createState() => _InterviewPanelState();
}

class _InterviewPanelState extends State<ApplicantInterviewPanel> {
  JobApplicantGroup get group => widget.group;
  List<ApplicantModel> get pending =>
      group.activeApplicants.where((a) => a.stage == 'pending').toList();
  List<ApplicantModel> get candidates => pending.where(_candidate).toList();
  List<ApplicantModel> get answered => pending.where(_hasAnswer).toList();
  bool _busy = false;
  bool _sending = false;
  Map<String, dynamic>? _job;
  PlanProduct? _many;
  int get left => _balance(_job);
  static int _balance(Map<String, dynamic>? data) {
    final q = data?['quota'];
    if (data?['available'] != true || q is! Map || q['minutesLeft'] == 0) {
      return 0;
    }
    return int.tryParse('${q['left']}') ?? 0;
  }

  String get balance {
    final q = _job?['quota'] as Map?;
    final label = switch (q?['kind']) {
      'trial' => '무료 체험',
      'job' => '이 공고',
      _ => '구독',
    };
    if (left == 0 && _job?['available'] == true) return '$label 전화 한도 소진';
    return '$label $left통${q?['minutesLeft'] == null ? '' : ' · ${q!['minutesLeft']}분'} 남음';
  }

  @override
  void initState() {
    super.initState();
    if (_showInterview(group)) _load();
  }

  Future<Map<String, dynamic>?> _read() async {
    try {
      return await PhoneInterviewApi.job(
        group.jobId,
      ).timeout(const Duration(seconds: 7));
    } catch (_) {
      return null;
    }
  }

  bool _failed = false;
  Future<void> _load() async {
    final job = await _read();
    if (!mounted) return;
    final quota = job?['quota'];
    setState(() {
      _job = job;
      _failed = job == null || quota is! Map;
      _many = null;
    });
    if (job?['available'] != true ||
        quota is! Map ||
        quota['left'] == null ||
        left > 0 ||
        candidates.isEmpty ||
        !const {'trial', 'job'}.contains(quota['kind']) ||
        pending.any(
          (a) => const {
            'queued',
            'calling',
            'inbound',
            'awaiting',
          }.contains(a.call?['call_status']),
        )) {
      return;
    }
    // 보유 상품까지 모두 확인한 뒤에만 구독을 제안한다.
    final bill = await BillingService.fetchSummary();
    if (!mounted || _job != job || bill.subscription != null || bill.fromLegacy) {
      return;
    }
    final plan = bill.subscriptionFor('many');
    if (plan?.phoneTerms != null) setState(() => _many = plan);
  }

  void _track(String event) => ClientTrackingService.instance.track(
    event,
    properties: {
      'source': 'applicant_phone_limit',
      'plan': 'many',
      'job_id': group.jobId,
    },
  );
  Future<void> _plans() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _track('subscription_offer_tap');
      await Navigator.pushNamed(
        context,
        '/subscribe',
        arguments: 'applicant_phone_limit',
      );
      if (mounted) await widget.onRefresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<T?> _sheet<T>(WidgetBuilder builder) => showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: builder,
  );

  Future<List<ApplicantModel>?> _pick(List<ApplicantModel> list) {
    final selected = <ApplicantModel>{};
    return _sheet<List<ApplicantModel>>(
      (ctx) => StatefulBuilder(
        builder:
            (ctx, update) => AppSheetFrame(
              title: '누구에게 전화할까요?',
              subtitle: balance,
              body: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final a in list)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(a.workerName),
                      subtitle: Text(
                        group.jobTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      value: selected.contains(a),
                      onChanged:
                          !selected.contains(a) && selected.length >= left
                              ? null
                              : (v) => update(() {
                                if (v == true) {
                                  selected.add(a);
                                } else {
                                  selected.remove(a);
                                }
                              }),
                    ),
                ],
              ),
              bottom: AppPrimaryButton(
                label:
                    selected.isEmpty
                        ? '지원자를 골라 주세요'
                        : '${selected.length}명 선택 · 질문 확인하기',
                onPressed:
                    selected.isEmpty
                        ? null
                        : () => Navigator.pop(ctx, selected.toList()),
              ),
            ),
      ),
    );
  }

  Future<void> _request() async {
    if (_busy || left < 1) return;
    setState(() => _busy = true);
    try {
      final available = candidates;
      final chosen = available.length == 1 ? available : await _pick(available);
      if (!mounted || chosen == null || chosen.isEmpty) return;
      final questions = interviewQuestions(_job);
      if (questions.isEmpty) {
        _notice('질문을 불러오지 못했어요. 다시 확인해 주세요.');
        await _load();
        return;
      }
      final yes = await confirmInterview(
        context,
        job: _job!,
        title: group.jobTitle,
        names: chosen.map((a) => a.workerName).toList(),
      );
      if (yes != true ||
          !mounted ||
          !await ensureAiConsent(context) ||
          !mounted) {
        return;
      }
      // 확인 이후 변경된 질문이나 부족한 잔여량으로 발신하지 않는다.
      setState(() => _sending = true);
      final latest = await _read();
      if (!mounted) return;
      if (!interviewTimeOpen(widget.nowKst())) {
        _notice('지금은 전화할 수 없어요. 채팅으로 연락해 주세요.');
        return;
      }
      if (_balance(latest) < chosen.length ||
          jsonEncode(interviewQuestions(latest)) != jsonEncode(questions)) {
        _notice('질문이나 남은 통화량을 다시 확인해 주세요. 전화는 요청하지 않았어요.');
        await _load();
        return;
      }
      final messages = <String>[];
      int queued = 0;
      for (final a in chosen) {
        if (!mounted) break;
        final r = await PhoneInterviewApi.requestRoom(a.chatRoomId!);
        if (r.queued) {
          queued++;
        } else {
          messages.add('${a.workerName} 님 · ${r.message}');
        }
      }
      if (!mounted) return;
      final title = queued > 0 ? '$queued명에게 전화 요청을 보냈어요' : '예약 결과를 확인해 주세요';
      setState(() => _sending = false);
      await showAppSheet(
        context,
        title: title,
        child: Text(
          [if (queued > 0) '전화가 끝나면 지원자 목록에 답변이 모여요.', ...messages].join('\n'),
          style: AppTextStyles.body1,
        ),
      );
      if (mounted) await widget.onRefresh();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _sending = false;
        });
      }
    }
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _results() async {
    final chat = await _sheet<ApplicantModel>(
      (ctx) => AppSheetFrame(
        title: '전화 면접 결과',
        subtitle: group.jobTitle,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final a in answered) ...[
              Text(a.workerName, style: AppTextStyles.h3),
              Text(
                a.call?['call_summary']?.toString() ?? '일부 답변을 받았어요.',
                style: AppTextStyles.body1,
              ),
              for (final item in (a.call?['call_answers'] as List? ?? const []))
                if (item is Map && item['answer'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${item['answer']}',
                      style: AppTextStyles.body2,
                    ),
                  ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, a),
                child: Text('${a.workerName} 님과 채팅하기'),
              ),
              const Divider(),
            ],
            if (_many != null) _offer(ctx),
          ],
        ),
      ),
    );
    if (chat != null && mounted) widget.onChat(chat);
  }

  Widget _offer([BuildContext? sheet]) {
    final p = _many!;
    return SubscriptionExposure(
      onView: () => _track('subscription_offer_view'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('남은 ${candidates.length}명도 확인할까요?', style: AppTextStyles.h3),
          const SizedBox(height: 6),
          Text(
            '${Platform.isIOS ? '매월' : '30일'} ${wonLabel(p.amount)} · ${p.phoneTerms}',
            style: AppTextStyles.body2,
          ),
          const SizedBox(height: 12),
          AppPrimaryButton(
            label: '구독 혜택 보기',
            height: 48,
            onPressed:
                _busy
                    ? null
                    : () {
                      if (sheet != null) Navigator.pop(sheet);
                      _plans();
                    },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_showInterview(group)) return const SizedBox.shrink();
    final list = candidates, results = answered;
    final missed =
        pending
            .where(
              (a) => const {
                'no_answer',
                'machine',
              }.contains(a.call?['call_status']),
            )
            .firstOrNull;
    final canAsk = list.isNotEmpty && left > 0;
    if (!canAsk &&
        results.isEmpty &&
        missed == null &&
        _many == null &&
        !_failed) {
      return const SizedBox.shrink();
    }
    final open = interviewTimeOpen(widget.nowKst());
    final single = list.length == 1 ? list.first : null;
    final direct = single ?? missed ?? results.firstOrNull ?? list.firstOrNull;
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Image.asset('assets/brand/iljui.png', width: 38, height: 38),
              const SizedBox(width: 8),
              const Text('아리', style: AppTextStyles.h3),
              const SizedBox(width: 8),
              if (_job?['quota'] != null)
                Expanded(
                  child: Text(
                    balance,
                    textAlign: TextAlign.end,
                    style: AppTextStyles.body2.copyWith(
                      color: AppColors.primaryDark,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            group.jobTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body2,
          ),
          if (results.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              results.length == 1
                  ? '${results.first.workerName} 님의 답변'
                  : '${results.length}명의 답변을 받았어요',
              style: AppTextStyles.h3,
            ),
            if (results.length == 1)
              Text(
                results.first.call?['call_summary']?.toString() ?? '',
                style: AppTextStyles.body1,
              ),
            TextButton(
              onPressed: _busy ? null : _results,
              child: const Text('면접 결과 보기'),
            ),
          ],
          if (missed != null) ...[
            Text(
              '${missed.workerName} 님이 전화를 받지 않았어요. 완료 횟수는 줄지 않아요.',
              style: AppTextStyles.body1,
            ),
            if (direct != missed)
              TextButton(
                onPressed: () => widget.onChat(missed),
                child: Text('${missed.workerName} 님과 채팅하기'),
              ),
          ],
          if (canAsk) ...[
            const SizedBox(height: 10),
            Text(
              single == null
                  ? '누구에게 전화해 볼까요?'
                  : '${single.workerName} 님께 전화해 볼까요?',
              style: AppTextStyles.h2,
            ),
            const SizedBox(height: 6),
            Text(
              open
                  ? '근무 가능한 시간과 경험을 대신 물어보고 답변을 정리해 드릴게요.'
                  : '오전 9시부터 저녁 8시 48분 전까지 요청할 수 있어요. 지금은 채팅으로 연락해 보세요.',
              style: AppTextStyles.body1,
            ),
            const SizedBox(height: 12),
            if (open)
              AppPrimaryButton(
                label: single == null ? '전화할 지원자 고르기' : '전화 면접 질문 확인하기',
                height: 48,
                onPressed: _busy ? null : _request,
                loading: _sending,
              ),
            if (open)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  '질문을 확인하고 요청해야 전화가 걸려요.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.caption,
                ),
              ),
            if (!open)
              TextButton(
                onPressed: widget.onRefresh,
                child: const Text('가능 시간 다시 확인'),
              ),
          ] else if (_many != null) ...[
            const SizedBox(height: 10),
            _offer(),
          ] else if (_failed)
            TextButton(
              onPressed: _load,
              child: const Text('전화 면접 가능 여부 다시 확인'),
            ),
          if (direct != null)
            TextButton(
              onPressed: _busy ? null : () => widget.onChat(direct),
              child: Text('${direct.workerName} 님과 직접 채팅'),
            ),
        ],
      ),
    );
  }
}
