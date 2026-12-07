part of 'applicant_management_screen.dart';

typedef _Entry = (ApplicantModel, JobApplicantGroup);
typedef _MessageKey = (int, int, DateTime?, String?);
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
  reply('답장할 사람', '지원자가 기다려요'),
  decide('뽑을지 정할 사람', '대화는 끝났어요'),
  wait('알바생 답 기다리는 중', '');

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
  final confirmed = <int>{}, worked = <int>{};
  int get mine =>
      sections[_Turn.reply]!.length + sections[_Turn.decide]!.length;

  _Turns(
    List<JobApplicantGroup> groups, {
    Set<_MessageKey> answered = const {},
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

class _TurnBoard extends StatefulWidget {
  final _Turns turns;
  final Future<void> Function() onRefresh;
  final VoidCallback? onWork;
  final VoidCallback onRegulars, onPublish;
  final ValueChanged<_Entry> onChat, onMenu;
  final ValueChanged<_Person> onOffer;
  final void Function(_Entry, String) onQuick;
  final Set<int> sending;
  final Future<DateTime?> Function(ApplicantModel) proposalTime;
  const _TurnBoard({
    required this.turns,
    required this.onRefresh,
    this.onWork,
    required this.onRegulars,
    required this.onPublish,
    required this.onChat,
    required this.onMenu,
    required this.onOffer,
    required this.onQuick,
    required this.sending,
    required this.proposalTime,
  });
  @override
  State<_TurnBoard> createState() => _TurnBoardState();
}

class _TurnBoardState extends State<_TurnBoard> {
  final anchors = {for (final t in _Turn.values) t: GlobalKey()};
  final closed = <_Turn>{};
  final touched = <_Turn>{};
  static String pref(_Turn t) => 'applicants.fold.${t.name}';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) {
        setState(
          () => closed.addAll(
            _Turn.values.where(
              (t) => !touched.contains(t) && prefs.getBool(pref(t)) == true,
            ),
          ),
        );
      }
    });
  }

  Future<void> toggle(_Turn t) async {
    touched.add(t);
    final close = !closed.contains(t);
    setState(() => close ? closed.add(t) : closed.remove(t));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(pref(t), close);
  }

  Widget counter(int count, String label, _Turn target, {bool hot = false}) =>
      Material(
        color: hot ? AppColors.warningLight : AppColors.bgMuted,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap:
              count == 0
                  ? null
                  : () {
                    final ctx = anchors[target]?.currentContext;
                    if (ctx != null) {
                      Scrollable.ensureVisible(
                        ctx,
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOut,
                      );
                    }
                  },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$count명',
                  style: AppTextStyles.h1.copyWith(
                    color: hot ? AppColors.warningDark : AppColors.textPrimary,
                  ),
                ),
                Text(label, style: AppTextStyles.body2),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final data = widget.turns;
    return Column(
      children: [
        Container(
          color: AppColors.bgCard,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 13,
                  child: counter(
                    data.mine,
                    data.mine > 0 ? '내 차례 · 답장하고 뽑기' : '내 차례 없음',
                    data.sections[_Turn.reply]!.isEmpty
                        ? _Turn.decide
                        : _Turn.reply,
                    hot: data.mine > 0,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 10,
                  child: counter(
                    data.sections[_Turn.wait]!.length,
                    '알바생 차례',
                    _Turn.wait,
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.onRefresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (data.people.isEmpty)
                    panel([
                      const Text('이 공고엔 아직 지원자가 없어요', style: AppTextStyles.h3),
                      const Text(
                        '바로 공개하면 지금부터 보여요.\n전에 함께 일한 분께 먼저 물어볼 수도 있어요.',
                        style: AppTextStyles.body2,
                      ),
                      button('바로 공개로 바꾸기', widget.onPublish, primary: true),
                      button('전에 일한 분께 묻기', widget.onRegulars),
                    ])
                  else if (data.mine == 0)
                    panel([
                      const Text('할 일 끝', style: AppTextStyles.h3),
                      const Text(
                        '새 지원자가 오면 알려 드려요',
                        style: AppTextStyles.body2,
                      ),
                    ]),
                  for (final t in _Turn.values)
                    if (data.sections[t]!.isNotEmpty) ...[
                      Row(
                        key: anchors[t],
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(t.title, style: AppTextStyles.h3),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.bgCard,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.full,
                                    ),
                                  ),
                                  child: Text(
                                    '${data.sections[t]!.length}',
                                    style: AppTextStyles.body2,
                                  ),
                                ),
                                if (t.hint.isNotEmpty)
                                  Text(t.hint, style: AppTextStyles.caption),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => toggle(t),
                            child: Text(
                              closed.contains(t) ? '펼치기 ▾' : '접기 ▴',
                              style: AppTextStyles.body2,
                            ),
                          ),
                        ],
                      ),
                      if (!closed.contains(t))
                        if (t == _Turn.wait)
                          panel([
                            for (final person in data.sections[t]!)
                              waiting(person),
                          ])
                        else
                          for (final person in data.sections[t]!)
                            card(person, t),
                    ],
                  ListTile(
                    tileColor: AppColors.bgCard,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    title: Text(
                      '확정 ${data.confirmed.length}명 · 함께 일한 ${data.worked.length}명',
                      style: AppTextStyles.body1,
                    ),
                    subtitle: const Text(
                      '뽑은 다음은 근무 칸에서 봐요',
                      style: AppTextStyles.body2,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: widget.onWork,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget panel(List<Widget> items, {Key? key}) => Container(
    key: key,
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.bgCard,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      boxShadow: AppShadows.card,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: items,
    ),
  );

  Widget button(String label, VoidCallback? callback, {bool primary = false}) =>
      AppPressScale(
        child: FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 46),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            backgroundColor: primary ? AppColors.primary : AppColors.bgMuted,
            foregroundColor: primary ? AppColors.bgCard : AppColors.textPrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
          onPressed: callback,
          child: Text(label, textAlign: TextAlign.center),
        ),
      );

  Widget identity(_Person person, {Widget? trailing, bool showAge = true}) {
    final a = person.target.$1;
    return Row(
      children: [
        CircleAvatar(
          backgroundColor: AppColors.bgMuted,
          foregroundColor: AppColors.textBody,
          child: Text(a.workerName.characters.firstOrNull ?? '?'),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(a.workerName, style: AppTextStyles.h3),
                  if (showAge && a.age > 0)
                    Text('${a.age}세', style: AppTextStyles.body2),
                ],
              ),
              Text(person.jobs, style: AppTextStyles.body2),
            ],
          ),
        ),
        if (trailing != null) trailing,
      ],
    );
  }

  Widget waiting(_Person person) {
    final a = person.target.$1;
    return identity(
      person,
      showAge: false,
      trailing: Flexible(
        child: FutureBuilder<DateTime?>(
          future: widget.proposalTime(a),
          initialData: a.proposedAt,
          builder: (_, snapshot) {
            final time = snapshot.data;
            final hours =
                time == null ? null : DateTime.now().difference(time).inHours;
            return Text(
              hours == null
                  ? '제안 보냄'
                  : hours <= 0
                  ? '방금 제안'
                  : '제안 보낸 지 $hours시간',
              style: AppTextStyles.body2,
              textAlign: TextAlign.end,
            );
          },
        ),
      ),
    );
  }

  Widget card(_Person person, _Turn t) {
    final a = person.target.$1;
    final reply = t == _Turn.reply;
    final minutes =
        a.lastSentAt == null
            ? null
            : max(0, DateTime.now().difference(a.lastSentAt!).inMinutes);
    final message = a.lastMessage ?? '';
    final quick =
        message.contains('주차')
            ? ['네, 주차돼요', '주차는 어려워요']
            : RegExp(r'가능|괜찮|돼요\?').hasMatch(message)
            ? ['네, 괜찮아요', '그건 어려워요']
            : ['네, 좋아요', '확인하고 바로 답드릴게요'];
    return panel([
      identity(
        person,
        trailing:
            !reply
                ? IconButton(
                  tooltip: '${a.workerName} 더 보기',
                  icon: const Icon(Icons.more_horiz),
                  onPressed: () => widget.onMenu(person.target),
                )
                : minutes == null
                ? null
                : Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color:
                          minutes >= 30
                              ? AppColors.warningLight
                              : AppColors.bgSoft,
                      borderRadius: BorderRadius.circular(AppRadius.full),
                    ),
                    child: Text(
                      minutes >= 30
                          ? '${max(1, minutes ~/ 60)}시간째 기다려요'
                          : '$minutes분째 기다려요',
                      style: AppTextStyles.captionBold.copyWith(
                        color:
                            minutes >= 30
                                ? AppColors.warningDark
                                : AppColors.textBody,
                      ),
                    ),
                  ),
                ),
      ),
      if (reply && message.isNotEmpty)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.bgMuted,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Text(message, style: AppTextStyles.body1),
        ),
      if (!reply && a.facts != null) facts(a.facts!),
      if (!reply)
        const Text('수락하면 근무 칸 근무표에 저절로 들어가요', style: AppTextStyles.caption),
      if (a.aiSummary?.trim().isNotEmpty == true)
        Text('아리 · 먼저 물어봤어요 · ${a.aiSummary}', style: AppTextStyles.body2),
      if (reply) ...[
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final text in quick)
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 46),
                  foregroundColor: AppColors.textBody,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed:
                    widget.sending.contains(a.workerId)
                        ? null
                        : () => widget.onQuick(person.target, text),
                child: Text(text),
              ),
          ],
        ),
        button('채팅에서 답장하기', () => widget.onChat(person.target), primary: true),
      ] else
        Row(
          children: [
            Expanded(
              flex: 2,
              child: button(
                '채용 제안',
                () => widget.onOffer(person),
                primary: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: button('채팅', () => widget.onChat(person.target))),
          ],
        ),
    ], key: ValueKey('applicant-${a.workerId}'));
  }

  Widget facts(Map<String, dynamic> facts) {
    dynamic field(String key, String name) =>
        facts[key] is Map ? facts[key][name] : null;
    final km = double.tryParse('${field('distance_km', 'value')}');
    final total = int.tryParse('${field('attendance', 'total')}'),
        attended = int.tryParse('${field('attendance', 'attended')}');
    final exp = field('experience', 'value')?.toString().trim();
    Widget cell(String value, String label, {bool trust = false}) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            textAlign: TextAlign.center,
            style: AppTextStyles.body1.copyWith(
              fontWeight: FontWeight.w700,
              color: trust ? AppColors.badgeSafe : AppColors.textPrimary,
            ),
          ),
          Text(label, style: AppTextStyles.caption),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.borderSub),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          cell(km == null ? '—' : '${km.toStringAsFixed(1)}km', '거리'),
          cell(
            total == 0
                ? '처음'
                : attended == null || total == null
                ? '—'
                : '$attended/$total',
            '지난 출근',
            trust: total != null && total > 0 && total == attended,
          ),
          cell(exp == null || exp.isEmpty ? '—' : exp, '경험'),
        ],
      ),
    );
  }
}
