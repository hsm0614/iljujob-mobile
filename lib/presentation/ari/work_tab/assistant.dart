part of 'work_tab.dart';

/// 근무 칸에서 연 아리(12-25 시안 #ari): 지금 보던 현장·날짜 그대로 확인할 일을 짚고,
/// 누르면 그 근무로, 뒤로 가면 보던 근무 칸으로 돌아온다. 목록은 서버 기록에서만 만든다(AI를 부르지 않는다).
class WorkAriScreen extends StatefulWidget {
  final AriBoardService service;
  final DateTime day;
  final int? site;
  final String siteName;
  const WorkAriScreen({super.key, required this.service, required this.day, required this.site, required this.siteName});

  @override
  State<WorkAriScreen> createState() => _WorkAriScreenState();
}

class _WorkAriScreenState extends State<WorkAriScreen> {
  late Future<List<BoardJson>> _data = _load();
  bool _canChat = false;

  @override
  void initState() {
    super.initState();
    AriAskService.enabled().then((v) => mounted ? setState(() => _canChat = v) : null);
  }

  Future<List<BoardJson>> _load() async {
    final monday = widget.day.subtract(Duration(days: widget.day.weekday - 1));
    final d = await Future.wait([
      widget.service.records(ariYmd(widget.day), widget.site),
      widget.service.records(ariYmd(widget.day.subtract(const Duration(days: 1))), widget.site),
      widget.service.week(ariYmd(monday)),
      widget.service.week(ariYmd(monday.add(const Duration(days: 7)))),
    ]);
    // 빈 응답을 '확인할 일 없음'이라고 하지 않는다
    if (d[0]['rows'] is! List || d[1]['rows'] is! List || d[2]['people'] is! List) throw StateError('work data');
    return d;
  }

  void _refresh() => setState(() {
    _data = _load();
  });

  Future<void> _go(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) _refresh();
  }

  List<Widget> _tasks(List<BoardJson> d) {
    final sites = boardRows(d[2]['sites']);
    String place(Object? id) => '${sites.where((s) => s['id'] == id).firstOrNull?['name'] ?? '현장 미정'}';
    Widget task(IconData icon, String title, String sub, VoidCallback onTap) => AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      children: [
        AppRow(leading: Icon(icon, size: 22, color: AppColors.textSecondary), title: title, subtitle: sub, chevron: true, onTap: onTap),
      ],
    );
    final seen = <Object?>{};
    final out = <Widget>[];
    for (final (i, dayName) in const ['오늘', '어제'].indexed) {
      final fixes = {for (final c in boardRows(d[i]['corrections'])) c['assignment_id']: c};
      for (final r in boardRows(d[i]['rows'])) {
        final id = r['assignment_id'];
        final who = '${place(r['site_id'])} · ${r['name']}';
        if (id is! int || seen.contains(id)) continue;
        if (fixes[id] != null) {
          final change = correctionChanges(fixes[id]!);
          out.add(task(Icons.edit_outlined, '출퇴근 시각을 확인해 주세요', change.isEmpty ? '$who · $dayName' : '$who · $change', () => _go(AriAssignmentScreen(id: id))));
        } else if (r['status'] == 'missing_out') {
          out.add(task(Icons.logout_rounded, '퇴근 기록이 비었어요', '$who · $dayName ${r['end']} 퇴근 예정', () => _go(AriAssignmentScreen(id: id, editMissingOut: true))));
        } else if (const {'no', 'absent', 'not_in'}.contains(r['status'])) {
          out.insert(0, task(Icons.schedule_rounded, i == 0 ? '도착했는지 물어볼까요?' : '출근 기록이 없어요', '$who · $dayName ${r['start']} 출근 예정',
              () => _go(i == 0 ? WorkArrivalAskScreen(service: widget.service, row: r, place: place(r['site_id']), day: widget.day) : AriAssignmentScreen(id: id))));
        } else {
          continue;
        }
        seen.add(id);
      }
    }
    final today = ariYmd(widget.day), last = ariYmd(widget.day.add(const Duration(days: 7)));
    final vacant = [
      for (final w in [d[2], d[3]])
        for (final s in boardRows(w['open']))
          if ('${s['date']}'.compareTo(today) >= 0 &&
              '${s['date']}'.compareTo(last) <= 0 &&
              (widget.site == null || s['site_id'] == widget.site))
            s,
    ];
    // 같은 날 같은 현장 빈자리는 한 줄로
    final groups = <String, List<BoardJson>>{};
    for (final s in vacant) {
      groups.putIfAbsent('${s['date']}|${s['site_id']}', () => []).add(s);
    }
    for (final g in groups.values) {
      out.add(task(Icons.person_add_alt_outlined, '${_shortDay(g.first['date'])} 빈자리 ${g.length}곳',
          '${place(g.first['site_id'])} · ${_timeRange(g.first)}${g.length > 1 ? ' 외' : ''}', () => Navigator.pop(context, ('vacant', g.first))));
    }
    return out;
  }

  Future<void> _ask([String? first]) => showAriAskSheet(
    context,
    half: true,
    first: first,
    // 답에서 근무 화면을 고르면 앱을 처음부터 열지 않고 보던 근무 칸으로 돌아간다(현장 고른 것 유지)
    onOpen: (route, _) {
      if (!workAriTabs.containsKey(route)) return false;
      if (mounted) Navigator.pop(context, (route, null));
      return true;
    },
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.bgPage,
    appBar: const AlbailjuAppBar(title: '아리'),
    body: FutureBuilder<List<BoardJson>>(
      future: _data,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const AppSkeletonList();
        if (snap.hasError) {
          return Center(child: AppHeadPill('확인할 일을 다시 불러오기', filled: false, onPressed: _refresh));
        }
        final tasks = _tasks(snap.requireData);
        return RefreshIndicator(
          onRefresh: () async {
            _refresh();
            await _data.then((_) {}, onError: (_) {});
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
            children: [
              Center(child: Iljui(size: 64, mood: tasks.isEmpty ? IljuiMood.happy : IljuiMood.wink)),
              const SizedBox(height: 12),
              Text(
                keepWords(tasks.isEmpty ? '지금 확인할 일이 없어요' : '확인할 일이 ${tasks.length}건 있어요'),
                textAlign: TextAlign.center,
                style: AppTextStyles.h2,
              ),
              const SizedBox(height: 4),
              Text(keepWords('${widget.siteName} · ${ariDay(ariYmd(widget.day))}'), textAlign: TextAlign.center, style: AppTextStyles.body2),
              const SizedBox(height: 20),
              ...tasks,
              const SizedBox(height: 4),
              Text(keepWords('물어보기 전에 누구에게 무엇을 보낼지 먼저 보여드려요.'), textAlign: TextAlign.center, style: KitText.meta),
              if (_canChat) ...[
                const SizedBox(height: 16),
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  children: [
                    // 서버 조회는 현장 이름으로 못 거른다 — 전체 현장이라고 적는다
                    AppRow(title: '내일 올 수 있는지 답 보기', subtitle: '모든 현장', chevron: true, onTap: () => _ask('내일 출근 확인')),
                  ],
                ),
                const SizedBox(height: 4),
                Center(child: AppTextLink('아리에게 직접 물어보기', onPressed: _ask)),
              ],
            ],
          ),
        );
      },
    ),
  );
}

/// 아리 답의 근무 화면 이름 → 근무 칸 탭 번호
const workAriTabs = {'work_week': 0, 'work_today': 1, 'work_records': 1, 'work_pay': 2, 'work_staff': 3};

/// 출근 기록이 없는 한 사람에게 도착했는지 묻기. 보내기 전 대상·글을 보여 주고, 물어본 것·답은 출근 기록이 아니다.
class WorkArrivalAskScreen extends StatefulWidget {
  final AriBoardService service;
  final BoardJson row;
  final String place;
  final DateTime day;
  const WorkArrivalAskScreen({super.key, required this.service, required this.row, required this.place, required this.day});

  @override
  State<WorkArrivalAskScreen> createState() => _WorkArrivalAskScreenState();
}

class _WorkArrivalAskScreenState extends State<WorkArrivalAskScreen> {
  late Future<BoardJson> _detail = _load();
  DateTime? _askedAt;
  bool _busy = false;

  int get _id => widget.row['assignment_id'] as int;
  String get _name => '${widget.row['name']}';
  // ponytail: 물어본 시각은 이 휴대폰에만 남긴다. 서버가 근무별로 주면 그 값으로
  String get _key => 'ari_arrival_ask_$_id';

  Future<BoardJson> _load() async {
    final p = await SharedPreferences.getInstance();
    _askedAt = DateTime.tryParse(p.getString(_key) ?? '');
    final a = await widget.service.request('GET', '/assignments/$_id');
    if (a['id'] == null) throw StateError('no assignment'); // 못 읽은 것을 '기록 없음'이라 하지 않는다
    return a;
  }

  void _refresh() => setState(() {
    _detail = _load();
  });

  void _say(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _ask(BoardJson a) async {
    final text = '$_name님, 오늘 ${widget.row['start']} ${widget.place} 근무에 도착하셨나요? 도착하셨다면 몇 시에 도착했는지 알려 주세요.';
    // 마지막으로 물어본 시각이 번호다 — 답이 끊긴 뒤 창을 닫고 다시 눌러도 같은 번호라 두 번 가지 않는다
    final requestId = 'work-ask-$_id-${_askedAt?.millisecondsSinceEpoch ?? 0}';
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ArrivalAskSheet(
        name: _name,
        sub: '${widget.place} · 오늘 ${widget.row['start']} 출근 예정',
        text: text,
        send: () async {
          final room = await AriService.workChatRoom(a);
          if (room == null) throw AriException('채팅방을 열지 못했어요. 잠시 뒤 다시 눌러 주세요.');
          await AriAskService.runCard({
            'path': '/api/ari/rooms/$room/message',
            'body': {'message': text, 'request_id': requestId, 'source': 'ari'},
          });
        },
      ),
    );
    if (sent != true) return;
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, DateTime.now().toUtc().toIso8601String());
    if (mounted) _refresh();
  }

  Future<void> _chat(BoardJson a) async {
    if (_busy) return;
    _busy = true;
    try {
      if (!await openAriWorkChat(context, a, owner: true) && mounted) _say('채팅방을 열지 못했어요. 잠시 뒤 다시 눌러 주세요.');
    } finally {
      _busy = false;
    }
    if (mounted) _refresh(); // 채팅을 보는 사이 출근을 찍었을 수 있다
  }

  Future<void> _phone(String phone) async {
    final call = await showAppChoiceSheet(
      context,
      title: '$_name님 번호예요',
      message: '전화를 걸면 내 번호가 상대에게 보일 수 있어요.',
      child: Text(phone, style: AppTextStyles.h2),
      confirmLabel: '전화 앱 열기',
      cancelLabel: '복사',
    );
    if (call == null || !mounted) return;
    if (call && await launchUrl(Uri(scheme: 'tel', path: phone.replaceAll('-', ''))).catchError((_) => false)) return;
    await Clipboard.setData(ClipboardData(text: phone));
    if (mounted) _say(call ? '전화 앱을 열지 못해 번호를 복사했어요.' : '번호를 복사했어요.');
  }

  Future<void> _write() async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AriAssignmentScreen(id: _id)));
    if (mounted) _refresh();
  }

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(child: Text(keepWords(label), style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary))),
        const SizedBox(width: 8),
        Text(value, style: KitText.name),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<BoardJson>(
    future: _detail,
    builder: (context, snap) {
      final a = snap.connectionState == ConnectionState.done ? snap.data : null;
      final inAt = (a?['record'] as Map?)?['in_at'], staff = a?['staff'] as Map?;
      final app = staff?['has_app'] == true, phone = '${staff?['phone'] ?? ''}';
      final asked = _askedAt;
      return Scaffold(
        backgroundColor: AppColors.bgCard,
        appBar: const AlbailjuAppBar(title: '출근 확인'),
        body: snap.hasError && snap.connectionState == ConnectionState.done
            ? Center(child: AppHeadPill('출근 기록을 다시 불러오기', filled: false, onPressed: _refresh))
            : a == null
            ? const AppSkeletonList()
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                children: [
                  AppRow(
                    leading: AppPersonAvatar(_name, id: staff?['id'], size: 44),
                    title: _name,
                    subtitle: '${widget.place} · ${ariDay(ariYmd(widget.day))}',
                  ),
                  const SizedBox(height: 16),
                  Center(child: Iljui(size: 56, mood: inAt != null ? IljuiMood.happy : IljuiMood.normal)),
                  const SizedBox(height: 8),
                  Text(
                    keepWords(inAt != null ? '${ariHm(inAt)} 출근 기록이 있어요' : asked != null ? '답변을 기다리고 있어요' : '출근 기록이 없어요'),
                    textAlign: TextAlign.center,
                    style: AppTextStyles.h2,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    keepWords(inAt != null
                        ? '근무 화면에서 시각을 확인할 수 있어요.'
                        : asked != null
                        ? '물어본 것만으로 출근 처리되지 않아요. 답은 채팅으로 와요.'
                        : app
                        ? '도착했지만 출근을 누르지 못했을 수도 있어요.'
                        : '앱을 쓰지 않는 분이라 채팅으로 물어볼 수 없어요. 번호로 연락해 주세요.'),
                    textAlign: TextAlign.center,
                    style: AppTextStyles.body2,
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(color: AppColors.bgSoft, borderRadius: BorderRadius.circular(AppRadius.lg)),
                    child: Column(
                      children: [
                        _line('근무 예정', '${widget.row['start']}–${widget.row['end']}'),
                        _line('출근 기록', inAt == null ? '아직 없음' : ariHm(inAt)),
                        if (asked != null) _line('물어본 시각', ariHm(asked.toIso8601String())),
                      ],
                    ),
                  ),
                  if (inAt == null) ...[
                    const SizedBox(height: 12),
                    Row(
                      spacing: 8,
                      children: [
                        if (app) Expanded(child: AppGrayButton(label: '채팅 열기', height: 48, onPressed: () => _chat(a))),
                        if (phone.isNotEmpty) Expanded(child: AppGrayButton(label: '번호 보기', height: 48, onPressed: () => _phone(phone))),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Center(child: AppTextLink(asked == null ? '출근 시각 직접 적기' : '답을 보고 출근 시각 적기', onPressed: _write)),
                  ],
                ],
              ),
        bottomNavigationBar: a == null
            ? null
            : AppBottomBar(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (inAt != null)
                      AppPrimaryButton(label: '근무 기록 보기', onPressed: _write)
                    else if (app && asked == null)
                      AppPrimaryButton(label: '도착했는지 물어보기', onPressed: () => _ask(a))
                    else
                      AppGrayButton(label: '확인할 일로 돌아가기', height: 52, onPressed: () => Navigator.pop(context)),
                    if (inAt == null && app && asked != null) Center(child: AppTextLink('다시 물어보기', gray: true, onPressed: () => _ask(a))),
                  ],
                ),
              ),
      );
    },
  );
}

class _ArrivalAskSheet extends StatefulWidget {
  final String name, sub, text;
  final Future<void> Function() send;
  const _ArrivalAskSheet({required this.name, required this.sub, required this.text, required this.send});

  @override
  State<_ArrivalAskSheet> createState() => _ArrivalAskSheetState();
}

class _ArrivalAskSheetState extends State<_ArrivalAskSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    setState(() => (_busy = true, _error = null));
    try {
      await widget.send();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      // 응답이 끊기면 갔는지 모른다 — 안 갔다고 단정하지 않는다
      if (mounted) setState(() => (_busy = false, _error = e is AriException ? '$e' : '보냈는지 확인하지 못했어요. 다시 눌러도 두 번 가지 않아요.'));
    }
  }

  @override
  Widget build(BuildContext context) => AppSheetFrame(
    title: '${widget.name}님에게 물어볼까요?',
    subtitle: widget.sub,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AppColors.bgSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
          child: Text(keepWords(widget.text), style: AppTextStyles.body1),
        ),
        const SizedBox(height: 10),
        Text(keepWords('${widget.name}님 한 명에게 내 채팅으로 가요. 답이 와도 출근 시각은 직접 확인해요.'), style: KitText.meta),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(keepWords(_error!), style: AppTextStyles.body2.copyWith(color: AppColors.error)),
          ),
      ],
    ),
    bottom: AppPrimaryButton(label: '${widget.name}님에게 보내기', loading: _busy, onPressed: _busy ? null : _go),
  );
}
