part of 'work_tab.dart';

enum _FillAction { ask, post, edit }

/// 사용자에게 보이는 날짜는 '12월 7일'(2026-12-07 꼴 금지).
String _actionDay(Object? ymd) {
  final d = DateTime.tryParse('$ymd');
  return d == null ? '$ymd' : '${d.month}월 ${d.day}일';
}

/// 같은 날 두 근무가 겹치나(밤샘은 다음 날까지). 끝과 시작이 맞닿으면 안 겹친다
bool hmOverlap(String s1, String e1, String s2, String e2, {int dayOffset = 0}) {
  int m(String t) => (int.tryParse(t.split(':').first) ?? 0) * 60 + (int.tryParse(t.split(':').last) ?? 0);
  final a = m(s1), c = m(s2), o = dayOffset * 1440; // 둘째 근무가 며칠 뒤에 시작하나(전날이면 -1)
  final b = m(e1) > a ? m(e1) : m(e1) + 1440, d = m(e2) > c ? m(e2) : m(e2) + 1440;
  return a < d + o && c + o < b;
}

/// 저장이 안 됐다고 말하는 시트 — 겹치는 근무가 있으면 날짜·현장·시간까지
Future<void> showShiftOverlap(BuildContext context, AriException e, {int done = 0}) => showAppSheet(
  context,
  title: done > 0 ? '일부만 넣었어요' : e.conflicts.isEmpty ? '저장하지 못했어요' : '근무가 겹쳐서 저장하지 않았어요',
  message: [
    if (done > 0) '$done일은 먼저 들어갔고, 남은 날은 아직 안 들어갔어요.',
    if (e.conflicts.isEmpty) e.message else if (done > 0) '겹치는 근무가 있어요.',
    for (final c in e.conflicts.take(5)) '${_shortDay(c['date'])} · ${c['site'] ?? '다른 근무'} ${c['start']}–${c['end']}',
    if (e.conflicts.length > 5) '외 ${e.conflicts.length - 5}일',
  ].join('\n'),
  confirmLabel: e.conflicts.isEmpty ? '확인' : '시간 다시 고르기',
);

extension _WorkActions on _WorkTabState {
  Future<TimeOfDay?> _numberTime(BuildContext ctx, TimeOfDay initial) =>
      pickTimeSheet(ctx, initial: initial, title: '시간 고르기');


  Future<BoardJson?> chooseSlot(List<BoardJson> slots) async {
    if (slots.length < 2) return slots.firstOrNull;
    return showModalBottomSheet<BoardJson>(
      context: context,
      isScrollControlled: true,
      builder:
          (ctx) => AppSheetFrame(
            title: '근무 고르기',
            bodyPadding: const EdgeInsets.only(top: 4, bottom: 30),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final s in slots)
                  AppSheetTile(
                    leading: AppPersonDot(
                      id: s['staff_id'],
                      name: '${s['name'] ?? ''}',
                    ),
                    title: "${s['name'] ?? '빈자리'} · ${_actionDay(s['date'])}",
                    subtitle: "${s['start']}–${s['end']}",
                    trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary),
                    onTap: () => Navigator.pop(ctx, s),
                  ),
              ],
            ),
          ),
    );
  }

  Future<void> attendanceLink(List<BoardJson> slots) async {
    if (slots.isEmpty) {
      notice('링크를 보낼 직원의 근무를 근무표에 먼저 추가해 주세요.');
      return;
    }
    final slot = await chooseSlot(slots);
    if (slot == null) return;
    final response = await api.request(
      'GET',
      "/assignments/${slot['assignment_id']}",
    );
    if (!mounted) return;
    final link = response['link_url'] as String?;
    if (link == null || link.isEmpty) {
      notice('이 근무의 출근 링크가 아직 없어요.');
      return;
    }
    await shareAriLink(
      context,
      link,
      "${slot['name']}님, ${_actionDay(slot['date'])} 근무 출근 링크예요.",
    );
  }

  Future<void> showLinks(Object? raw, String title) async {
    final rows = boardRows(raw).where((s) => s['link_url'] != null).toList();
    if (rows.isEmpty) {
      notice(title);
      return;
    }
    await showAppSheet(
      context,
      title: title,
      message: '링크를 복사해 직원에게 보내 주세요.',
      child: Column(
        children: [
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppGrayButton(
                label: "${r['name'] ?? '직원'} 링크 복사",
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: r['link_url']));
                  if (mounted) notice('링크를 복사했어요.');
                },
              ),
            ),
        ],
      ),
    );
  }

  Future<void> addSite() async {
    var name = '', address = '';
    final ok = await showAppSheet(
      context,
      title: '다른 현장 추가',
      confirmLabel: '추가',
      cancelLabel: '취소',
      child: Column(
        children: [
          TextField(
            decoration: appUnderlineInput('현장 이름'),
            onChanged: (v) => name = v.trim(),
          ),
          TextField(
            decoration: appUnderlineInput('주소'),
            onChanged: (v) => address = v.trim(),
          ),
        ],
      ),
    );
    if (!ok) return;
    if (name.isEmpty) throw AriException('현장 이름을 적어 주세요.');
    await api.addSite(name, address);
  }

  Future<void> slotMenu(
    BoardJson s,
    BoardJson week,
    List<BoardJson> sites,
  ) async {
    final rest =
        s['schedule_id'] != null &&
        s['has_record'] != true &&
        s['in_at'] == null;
    // 라벨 · 아이콘 · 보조 문장. '빼기'만 빨강.
    final items = <(String, IconData, String)>[
      ('자세히 보기', Icons.receipt_long_outlined, '찍힌 시간과 수정 기록'),
      ('고치기', Icons.edit_outlined, s['schedule_id'] == null ? '출근·퇴근 시간을 고쳐요' : '이날 하루만 고쳐요. 다음 주는 그대로예요'),
      // 계약에서 온 반복은 상대 동의가 먼저다. 직접 만든 반복인지는 서버만 알아서, 된다고 답할 때만 연다
      if (rest && s['schedule_editable'] == true) ('앞으로 계속 바꾸기', Icons.event_repeat_rounded, '고른 날부터 매주 반복을 바꿔요'),
      ('복사하기', Icons.content_copy_outlined, '다른 날짜에 같은 근무를 넣어요'),
      ('대타 구하기', Icons.swap_horiz_rounded, '내 사람에게 먼저 물어봐요'),
      ('메모 남기기', Icons.sticky_note_2_outlined, '직원과 볼 메모를 적어요'),
      // 근무표(매주 반복)로 생긴 칸이고 아직 출퇴근 기록이 없을 때만 — 그날만 쉬기(12-07 아리 창 버튼 이전)
      if (rest) ('이날 쉬는 날로', Icons.event_busy_outlined, '이날만 바꿔요'),
      ('빼기', Icons.remove_circle_outline_rounded, '보내기를 눌러 직원에게 알려요'),
    ];
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder:
          (ctx) => AppSheetFrame(
            title: "${s['name'] ?? '빈자리'} · ${_actionDay(s['date'])} ${_timeRange(s)}시",
            bodyPadding: const EdgeInsets.only(top: 4, bottom: 30),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (label, icon, meta) in items)
                  AppSheetTile(
                    icon: icon,
                    title: label,
                    subtitle: meta,
                    destructive: label == '빼기',
                    onTap: () => Navigator.pop(ctx, label),
                  ),
              ],
            ),
          ),
    );
    if (!mounted || action == null) return;
    if (action == '자세히 보기') {
      if (s['assignment_id'] != null)
        await detail(s['assignment_id']);
      else
        notice('배정된 직원이 없는 근무예요.');
      return;
    }
    if (action == '복사하기') {
      final target = await showDatePicker(
        context: context,
        initialDate: DateTime.parse(
          '${s['date']}',
        ).add(const Duration(days: 1)),
        firstDate: DateTime.parse('${s['date']}').add(const Duration(days: 1)),
        lastDate: DateTime(2100),
      );
      if (target != null && mounted) {
        await editSlot({
          ...s,
          'date': ariYmd(target),
          'slot_id': null,
          'assignment_id': null,
        }, sites);
      }
      return;
    }
    if (action == '메모 남기기') {
      final controller = TextEditingController(
        text: s['memo']?.toString() ?? '',
      );
      final saved = await showAppSheet(
        context,
        title: '근무 메모',
        confirmLabel: '저장',
        cancelLabel: '취소',
        child: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(hintText: '직원과 볼 메모를 적어 주세요'),
        ),
      );
      if (saved && s['slot_id'] != null) {
        await api.update(s['slot_id'], {'memo': controller.text.trim()});
      }
      controller.dispose();
      return;
    }
    if (action == '고치기') {
      await editSlot(s, sites);
      return;
    }
    if (action == '앞으로 계속 바꾸기') {
      await editRepeat(s);
      return;
    }
    if (action == '대타 구하기') {
      await fill(s, week, sites);
      return;
    }
    if (action == '이날 쉬는 날로') {
      if (await showAppSheet(
        context,
        title: '이날 쉬는 날로',
        message:
            "${s['name'] ?? '직원'}님의 ${_actionDay(s['date'])} 근무만 빼요. 다음 주부터는 그대로예요.",
        cancelLabel: '취소',
        confirmLabel: '이날 쉬어요',
      )) {
        final id = s['schedule_id'];
        await AriService.scheduleOff(
          id is num ? id.toInt() : int.parse('$id'),
          '${s['date']}',
        );
      }
      return;
    }
    if (await showAppSheet(
      context,
      title: '이 근무를 뺄까요?',
      cancelLabel: '취소',
      confirmLabel: '빼기',
      destructive: true,
    )) {
      await api.remove(s['slot_id']);
    }
  }

  /// 이 사람의 다른 근무(다른 현장 포함)와 시간이 겹치는 날 → '성수 쇼룸 10:00–18:00'.
  /// 저장 전에 먼저 알린다. 못 읽으면 막지 않고 보내고, 마지막 판단은 서버(409 SHIFT_OVERLAP)가 한다.
  Future<Map<String, String>> _overlaps(Object staffId, Set<String> dates, String start, String end, {Object? skipSlot}) async {
    final out = <String, String>{};
    final weeks = <String, BoardJson>{};
    for (final ymd in dates) {
      // 같은 날 → 전날 밤샘 → 다음 날 새벽
      for (final off in const [0, -1, 1]) {
      if (out.containsKey(ymd)) break;
      final d = DateTime.parse('${ymd}T00:00:00Z').add(Duration(days: off));
      final mon = ariYmd(d.subtract(Duration(days: d.weekday - 1)));
      try {
        final week = weeks[mon] ??= await api.week(mon);
        final days = boardRows(week['people']).where((p) => p['staff_id'] == staffId).firstOrNull?['days'] as List?;
        final hit = boardRows(days?.elementAtOrNull(d.weekday - 1)).where((s) =>
            s['slot_id'] != skipSlot &&
            hmOverlap(start, end, '${s['start']}', '${s['end']}', dayOffset: off)).firstOrNull;
        if (hit != null) {
          final site = currentSites.where((x) => x['id'] == hit['site_id']).firstOrNull?['name'];
          out[ymd] = '${off == 0 ? '' : '${_actionDay(ariYmd(d))} '}${site == null ? '' : '$site '}${hit['start']}–${hit['end']}';
        }
      } catch (_) {}
      }
    }
    return out;
  }

  /// 저장했으면 true(다시 부르기가 취소 시 그만둠으로 되돌릴 때 씀)
  Future<bool> editSlot(
    BoardJson s,
    List<BoardJson> sites, {
    bool wageOnly = false,
  }) async {
    int? wage;
    var start = s['start'] as String? ?? '09:00',
        end = s['end'] as String? ?? '18:00';
    var kind = s['kind']?.toString() ?? '';
    var site = s['site_id'] ?? selectedSite ?? sites.firstOrNull?['id'];
    final editing = s['slot_id'] != null;
    var repeat = false, saving = false;
    final selectedDays = <int>{DateTime.parse('${s['date']}').weekday};
    final pickedDates = <String>{'${s['date']}'};
    final staff = boardRows((await api.request('GET', '/staff'))['staff']);
    if (!mounted) return false; // 직원 목록을 받는 사이 화면을 나갔으면 그만둔다
    var selectedStaff = s['staff_id'];
    var memo = '';
    var vacant = false;
    var withMemo = false;
    String place() => '${sites.where((l) => l['id'] == site).firstOrNull?['name'] ?? '우리 가게'}';
    String repeatText() {
      final days = (selectedDays.toList()..sort()).map((d) => '월화수목금토일'[d - 1]).join('·');
      return '매주 $days $start–${end.compareTo(start) < 0 ? '다음 날 ' : ''}$end, ${_shortDay(pickedDates.first)}부터 계속 반복해요.';
    }

    Future<void> send() async {
      final times = {
        'start_time': start,
        'end_time': end,
        'kind': kind.trim().isEmpty ? null : kind.trim(),
        if (memo.trim().isNotEmpty) 'memo': memo.trim(),
      };
      if (editing) {
        await api.update(s['slot_id'], {
          ...times,
          if (site != null && site > 0) 'site_id': site,
        });
        return;
      }
      for (final date in pickedDates.toList()..sort()) {
        await api.addSlot({
          ...times,
          'work_date': date,
          if (selectedStaff != null) 'staff_id': selectedStaff,
          if (s['wage'] != null) 'hourly_wage': s['wage'],
          if (repeat) 'repeat_weekdays': selectedDays.toList()..sort(),
          'place':
              sites.where((l) => l['id'] == site).firstOrNull?['address'] ??
              sites.where((l) => l['id'] == site).firstOrNull?['name'],
        }, sites.length > 1 ? site : null);
        if (pickedDates.length > 1) pickedDates.remove(date); // 들어간 날은 다시 보내지 않는다
      }
    }

    /// 저장까지 끝났으면 true. 겹치거나 실패하면 적은 내용을 둔 채 이 화면에 남는다
    Future<bool> submit(BuildContext ctx) async {
      if (start == end) {
        await showAppSheet(ctx, title: '시작과 끝 시간이 같아요', message: '시간을 다르게 골라 주세요.');
        return false;
      }
      final name = '${staff.where((p) => p['id'] == selectedStaff).firstOrNull?['name'] ?? s['name'] ?? '직원'}';
      // 반복은 앞으로 4주를 미리 본다. 그 뒤는 서버가 본다
      final first = DateTime.parse('${(pickedDates.toList()..sort()).first}T00:00:00Z');
      final look = repeat
          ? {for (var i = 0; i < 28; i++) if (selectedDays.contains(first.add(Duration(days: i)).weekday)) ariYmd(first.add(Duration(days: i)))}
          : pickedDates;
      final clash = vacant || selectedStaff == null
          ? <String, String>{}
          : await _overlaps(selectedStaff, look, start, end, skipSlot: s['slot_id']);
      if (!ctx.mounted) return false;
      if (clash.isNotEmpty) {
        final free = pickedDates.where((d) => !clash.containsKey(d)).toList();
        final skip = !editing && !repeat && free.isNotEmpty;
        final ok = await showAppSheet(
          ctx,
          title: '${clash.length == 1 ? _actionDay(clash.keys.first) : '${clash.length}일'}에 근무가 겹쳐요',
          message: clash.entries.map((e) => '${_actionDay(e.key)} · ${e.value}').join('\n'),
          confirmLabel: skip ? '겹치는 날 빼고 ${free.length}일 넣기' : '시간 다시 고르기',
          cancelLabel: skip ? '시간 다시 고르기' : null,
        );
        if (!ok || !skip || !ctx.mounted) return false;
        pickedDates.removeAll(clash.keys);
      }
      if (repeat) {
        final ok = await showAppSheet(
          ctx,
          title: '매주 반복으로 넣을까요?',
          confirmLabel: '매주 반복 넣기',
          cancelLabel: '취소',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Text('$name님 · ${place()}', style: KitText.name),
              Text(keepWords(repeatText()), style: AppTextStyles.body1),
              Text(keepWords('끝나는 날은 없어요. 하루만 쉬는 날은 근무표에서 따로 뺄 수 있어요.'), style: KitText.meta),
              Text(keepWords('저장만으로는 $name님에게 알리지 않아요. 근무표 보내기를 눌러야 가요.'), style: KitText.meta),
            ],
          ),
        );
        if (!ok || !ctx.mounted) return false;
      }
      final count = pickedDates.length;
      try {
        await send();
        return true;
      } catch (e) {
        if (!ctx.mounted || await handleWorkTabPaid(ctx, e) || !ctx.mounted) return false;
        final done = count - pickedDates.length; // 여러 날 중 먼저 들어간 날
        if (e is AriException) {
          await showShiftOverlap(ctx, e, done: done);
        } else {
          await showAppSheet(ctx, title: '저장됐는지 확인하지 못했어요', message: '적은 내용은 그대로 있어요. 근무표에 들어갔는지 먼저 확인해 주세요.');
        }
        return false;
      }
    }

    final save =
        wageOnly
            ? await showAppSheet(
              context,
              title: '시급 넣기',
              message: "${_actionDay(s['date'])} · ${s['name'] ?? '빈자리'}",
              confirmLabel: '저장',
              cancelLabel: '취소',
              child: TextField(
                decoration: const InputDecoration(labelText: '이 근무의 시급 (원)'),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (value) => wage = int.tryParse(value),
              ),
            )
            : await Navigator.push<bool>(
                  context,
                  MaterialPageRoute<bool>(
                    builder:
                        (_) => StatefulBuilder(
                          builder: (ctx, set) {
                            Future<void> pickTime(bool isStart) async {
                              final parts = (isStart ? start : end).split(':');
                              final t = await _numberTime(
                                ctx,
                                TimeOfDay(
                                  hour: int.parse(parts[0]),
                                  minute: int.parse(parts[1]),
                                ),
                              );
                              if (t != null && ctx.mounted) {
                                set(() {
                                  final hm =
                                      "${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}";
                                  if (isStart) {
                                    start = hm;
                                  } else {
                                    end = hm;
                                  }
                                });
                              }
                            }

                            final dates = pickedDates.toList()..sort();
                            final dateText =
                                dates.length == 1
                                    ? _actionDay(dates.first)
                                    : '${_actionDay(dates.first)} 외 ${dates.length - 1}일';
                            return Scaffold(
                              backgroundColor: Colors.white,
                              appBar: AppBar(
                                backgroundColor: Colors.white,
                                surfaceTintColor: Colors.white,
                                elevation: 0,
                                scrolledUnderElevation: 0,
                                title: Text(
                                  editing ? '근무 고치기' : '근무 넣기',
                                  style: AppTextStyles.h3,
                                ),
                              ),
                              body: SafeArea(
                                child: Column(
                                  children: [
                                    Expanded(
                                      child: ListView(
                                        padding: const EdgeInsets.fromLTRB(
                                          18,
                                          6,
                                          18,
                                          18,
                                        ),
                                        children: [
                                          if (!editing &&
                                              staff.isNotEmpty &&
                                              !vacant) ...[
                                            Text('직원', style: KitText.label),
                                            const SizedBox(height: 8),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              children: [
                                                for (final person in staff)
                                                  GestureDetector(
                                                    onTap:
                                                        () => set(
                                                          () =>
                                                              selectedStaff =
                                                                  person['id'],
                                                        ),
                                                    child: AppPersonChip(
                                                      '${person['name']}',
                                                      id: person['id'],
                                                      selected:
                                                          selectedStaff ==
                                                          person['id'],
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 16),
                                          ] else if (editing || vacant) ...[
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 16,
                                              ),
                                              child: Align(
                                                alignment: Alignment.centerLeft,
                                                child:
                                                    vacant || s['name'] == null
                                                        ? const AppStatusChip(
                                                          '빈자리',
                                                        )
                                                        : AppPersonChip(
                                                          '${s['name']}',
                                                          id: s['staff_id'],
                                                          selected: true,
                                                        ),
                                              ),
                                            ),
                                          ],
                                          if (sites.length > 1) ...[
                                            Text('현장', style: KitText.label),
                                            const SizedBox(height: 8),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              children: [
                                                for (final l in sites)
                                                  AppFilterPill(
                                                    '${l['name']}',
                                                    selected: site == l['id'],
                                                    onTap:
                                                        () => set(
                                                          () => site = l['id'],
                                                        ),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 16),
                                          ],
                                          TextFormField(
                                            initialValue: kind,
                                            decoration: appUnderlineInput(
                                              '이름표 (선택)',
                                            ),
                                            maxLength: 20,
                                            onChanged: (value) => kind = value,
                                          ),
                                          const SizedBox(height: 8),
                                          AppFieldGroup(
                                            children: [
                                              AppField(
                                                label: '출근',
                                                value: start,
                                                onTap: () => pickTime(true),
                                              ),
                                              appRowDivider,
                                              AppField(
                                                label: '퇴근',
                                                value: end,
                                                onTap: () => pickTime(false),
                                              ),
                                              appRowDivider,
                                              AppField(
                                                label: '시급',
                                                value:
                                                    s['wage'] == null
                                                        ? '직원 기본 시급'
                                                        : '${s['wage']}원',
                                                placeholder: s['wage'] == null,
                                              ),
                                            ],
                                          ),
                                          if (!editing && !vacant && selectedStaff != null) ...[
                                            AppSegment<bool>(
                                              items: const [(false, '고른 날만'), (true, '매주 반복')],
                                              value: repeat,
                                              onChanged: (v) => set(() {
                                                repeat = v;
                                                // 반복은 시작하는 날 하나로만 센다
                                                pickedDates.removeAll(dates.skip(1).toList());
                                                selectedDays
                                                  ..clear()
                                                  ..add(DateTime.parse(dates.first).weekday);
                                              }),
                                            ),
                                            const SizedBox(height: 12),
                                          ],
                                          if (!editing)
                                            AppFieldGroup(
                                              children: [
                                                AppField(
                                                  label: repeat ? '시작하는 날' : '날짜',
                                                  value: repeat ? _shortDay(dates.first) : dateText,
                                                  onTap: () async {
                                                    final picked =
                                                        await showDatePicker(
                                                          context: ctx,
                                                          initialDate:
                                                              DateTime.parse(
                                                                '${s['date']}',
                                                              ),
                                                          firstDate: DateTime(
                                                            2020,
                                                          ),
                                                          lastDate: DateTime(
                                                            2100,
                                                          ),
                                                        );
                                                    if (picked == null) return;
                                                    final ymd = ariYmd(picked);
                                                    set(() {
                                                      if (repeat) {
                                                        if (selectedDays.length == 1) selectedDays.clear();
                                                        selectedDays.add(picked.weekday);
                                                        pickedDates..clear()..add(ymd);
                                                        return;
                                                      }
                                                      // 이미 고른 날을 다시 누르면 뺀다(마지막 하루는 남김)
                                                      if (!pickedDates.add(
                                                            ymd,
                                                          ) &&
                                                          pickedDates.length >
                                                              1) {
                                                        pickedDates.remove(ymd);
                                                      }
                                                    });
                                                  },
                                                ),
                                              ],
                                            ),
                                          Wrap(
                                            spacing: 8,
                                            children: [
                                              AppHeadPill(
                                                withMemo ? '− 메모' : '+ 메모',
                                                filled: false,
                                                onPressed:
                                                    () => set(
                                                      () =>
                                                          withMemo = !withMemo,
                                                    ),
                                              ),
                                              if (!editing)
                                                AppHeadPill(
                                                  vacant ? '− 빈자리로' : '+ 빈자리로',
                                                  filled: false,
                                                  onPressed:
                                                      () => set(() {
                                                        vacant = !vacant;
                                                        if (vacant) {
                                                          selectedStaff = null;
                                                          repeat = false;
                                                        } else {
                                                          selectedStaff =
                                                              s['staff_id'];
                                                        }
                                                      }),
                                                ),
                                            ],
                                          ),
                                          if (withMemo)
                                            TextField(
                                              maxLines: 3,
                                              decoration: appUnderlineInput(
                                                '메모',
                                                hint: '직원과 볼 메모를 적어 주세요',
                                              ),
                                              onChanged: (v) => memo = v,
                                            ),
                                          if (repeat && !editing) ...[
                                            const SizedBox(height: 12),
                                            const Text('반복하는 요일', style: KitText.label),
                                            const SizedBox(height: 8),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: [
                                                for (var i = 1; i <= 7; i++)
                                                  AppFilterPill(
                                                    '월화수목금토일'[i - 1],
                                                    selected: selectedDays.contains(i),
                                                    // 시작하는 날의 요일은 뺄 수 없다(서버 규칙)
                                                    onTap: () => set(() {
                                                      if (i != DateTime.parse(dates.first).weekday && !selectedDays.add(i)) selectedDays.remove(i);
                                                    }),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 10),
                                            Text(keepWords(repeatText()), key: const ValueKey('repeat-summary'), style: AppTextStyles.body2),
                                          ],
                                        ],
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        18,
                                        8,
                                        18,
                                        12,
                                      ),
                                      child: AppPrimaryButton(
                                        label: editing ? '저장' : repeat ? '매주 반복 확인하기' : '${dates.length}일 넣기',
                                        loading: saving,
                                        onPressed: saving ? null : () async {
                                          set(() => saving = true);
                                          try {
                                            if (await submit(ctx) && ctx.mounted) Navigator.pop(ctx, true);
                                          } finally {
                                            if (ctx.mounted) set(() => saving = false);
                                          }
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                  ),
                ) ??
                false;
    if (!save) return false;
    if (wageOnly) {
      final amount = wage;
      if (amount == null || amount < 1000 || amount > 1000000) {
        throw AriException('시급은 1,000~1,000,000원으로 적어 주세요.');
      }
      await api.update(s['slot_id'], {'hourly_wage': amount});
      return true;
    }
    return true;
  }

  /// 매주 반복을 고른 날부터 바꾸기. 그 앞의 근무와 출퇴근 기록은 그대로
  Future<void> editRepeat(BoardJson s) async {
    final id = (s['schedule_id'] as num).toInt();
    final old = boardRows((await api.staffDetail((s['staff_id'] as num).toInt()))['schedules']).where((x) => x['id'] == id).firstOrNull;
    if (!mounted) return;
    if (old == null) throw AriException('반복 근무를 확인하지 못했어요. 근무표를 새로 불러와 주세요.');
    final tomorrow = DateTime.parse('${ariYmd(day)}T00:00:00Z').add(const Duration(days: 1));
    final picked = DateTime.parse('${s['date']}T00:00:00Z');
    final from = picked.isBefore(tomorrow) ? tomorrow : picked; // 서버는 내일부터만 받는다
    final days = '${old['weekdays']}'.split(',').map(int.parse).toSet();
    var start = '${old['start_time']}'.substring(0, 5), end = '${old['end_time']}'.substring(0, 5);
    String text() => '매주 ${(days.toList()..sort()).map((d) => '월화수목금토일'[d - 1]).join('·')} $start–${end.compareTo(start) < 0 ? '다음 날 ' : ''}$end';
    final before = text();
    final ok = await showAppSheet(
      context,
      title: '${_shortDay(ariYmd(from))}부터 계속 바꿀까요?',
      message: '${s['name'] ?? '직원'}님 · ${currentSites.where((x) => x['id'] == s['site_id']).firstOrNull?['name'] ?? '우리 가게'}',
      confirmLabel: '이날부터 계속 바꾸기',
      cancelLabel: '취소',
      child: StatefulBuilder(builder: (ctx, set) {
        Future<void> time(bool isStart) async {
          final p = (isStart ? start : end).split(':');
          final t = await _numberTime(ctx, TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])));
          if (t == null || !ctx.mounted) return;
          final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
          set(() => isStart ? start = hm : end = hm);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (var i = 1; i <= 7; i++)
                AppFilterPill('월화수목금토일'[i - 1], selected: days.contains(i), onTap: () => set(() {
                  if (!days.add(i) && days.length > 1) days.remove(i);
                })),
            ]),
            const SizedBox(height: 12),
            AppFieldGroup(children: [
              AppField(label: '출근', value: start, onTap: () => time(true)),
              appRowDivider,
              AppField(label: '퇴근', value: end, onTap: () => time(false)),
            ]),
            Text(keepWords('지금  $before'), style: KitText.meta),
            Text(keepWords('바꾼 뒤  ${text()}'), style: KitText.name),
            const SizedBox(height: 6),
            Text(keepWords('그 전 근무와 이미 찍은 기록은 그대로예요.'), style: KitText.meta),
          ],
        );
      }),
    );
    if (!ok) return;
    if (start == end) throw AriException('시작과 끝 시간을 다르게 골라 주세요.');
    if (text() == before) return notice('바뀐 것이 없어 그대로 뒀어요.');
    await api.updateSchedule(id, ariYmd(from), {'weekdays': days.toList()..sort(), 'start_time': start, 'end_time': end});
    if (mounted) notice('${_shortDay(ariYmd(from))}부터 반복 근무를 바꿨어요.');
  }

  Future<void> copyLastWeek(BoardJson week) async {
    final source = await api.week(
      ariYmd(monday.subtract(const Duration(days: 7))),
    );
    final count =
        weekSlots(source).where((s) => s['schedule_id'] == null).length;
    if (!mounted) return;
    final ok = await showAppSheet(
      context,
      title: '지난주 그대로 복사',
      message: '지난주 근무 $count개를 이번 주로 복사할까요? 근무표가 만든 반복 근무는 이미 있어요.',
      confirmLabel: '복사하기',
      cancelLabel: '취소',
    );
    if (!ok) return;
    final result = await api.copySlots(
      ariYmd(monday.subtract(const Duration(days: 7))),
      dateAt(0),
      'week',
    );
    if (mounted) {
      notice(
        '${result['created'] ?? 0}개 복사했어요 · ${result['skipped'] ?? 0}개는 이미 있어 건너뛰었어요',
      );
    }
  }

  Future<void> fill(BoardJson s, BoardJson week, List<BoardJson> sites) async {
    int? assignment = s['assignment_id'];
    final candidates =
        assignment == null
            ? <String, dynamic>{}
            : await api.candidates(assignment);
    if (!candidates.containsKey('candidates')) assignment = null;
    final people = boardRows(candidates['candidates'] ?? week['people']);
    final selected = <BoardJson>{};
    final site = sites.where((l) => l['id'] == s['site_id']).firstOrNull;
    bool instant = false;
    _FillAction? action;
    if (!mounted) return;
    final ok = await showAppSheet(
      context,
      title: '채우기',
      message:
          "${site?['name'] ?? ''} · ${_actionDay(s['date'])} · ${s['start']}–${s['end']}",
      confirmLabel: '닫기',
      child: StatefulBuilder(
        builder:
            (ctx, set) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _heading('1. 내 사람에게 먼저 물어보기'),
                if (people.isEmpty) const Text('지금 물어볼 사람이 없어요.'),
                for (final p in people)
                  AppRow(
                    leading: AppPersonDot(
                      id: p['id'] ?? p['staff_id'],
                      name: '${p['name']}',
                    ),
                    title: '${p['name']}',
                    trailing: Icon(
                      selected.contains(p)
                          ? Icons.check_circle_rounded
                          : Icons.circle_outlined,
                      size: 22,
                      color:
                          selected.contains(p)
                              ? AppColors.primaryDark
                              : AppColors.textDisabled,
                    ),
                    onTap:
                        selected.length >= 10 && !selected.contains(p)
                            ? null
                            : () => set(() {
                              if (!selected.remove(p)) selected.add(p);
                            }),
                  ),
                AppPrimaryButton(
                  label: '체크한 분께 물어보기',
                  onPressed:
                      selected.isEmpty
                          ? null
                          : () {
                            action = _FillAction.ask;
                            Navigator.pop(ctx, true);
                          },
                ),
                const Text("먼저 '할게요' 한 분으로 정해져요.", style: AppTextStyles.body2),
                const SizedBox(height: 16),
                _heading('2. 내 사람 중에 없으면 공고로'),
                AppSegment<bool>(
                  items: const [(false, '무료'), (true, '바로 공개')],
                  value: instant,
                  onChanged: (v) => set(() => instant = v),
                ),
                const SizedBox(height: 8),
                AppGrayButton(
                  label: '이 조건으로 공고 올리기',
                  onPressed: () {
                    action = _FillAction.post;
                    Navigator.pop(ctx, true);
                  },
                ),
                if (s['assignment_id'] == null) ...[
                  const SizedBox(height: 8),
                  AppGrayButton(
                    label: '빈자리 시간·현장 바꾸기',
                    onPressed: () {
                      action = _FillAction.edit;
                      Navigator.pop(ctx, true);
                    },
                  ),
                ],
              ],
            ),
      ),
    );
    if (!mounted || !ok || action == null) return;
    if (action == _FillAction.edit) {
      await editSlot(s, sites);
      return;
    }
    if (action == _FillAction.post) {
      await Navigator.pushNamed(
        context,
        '/post_job',
        arguments: <String, dynamic>{
          'workSlot': {
            ...s,
            'site': site,
            'choice': instant ? 'instant' : 'free',
          },
        },
      );
      return;
    }
    if (selected.isEmpty) throw AriException('물어볼 사람을 골라 주세요.');
    final response = await api.ask(s['slot_id'], assignment, selected.toList());
    if (mounted) {
      await showLinks(
        response['offers'] ?? response['asked'],
        '선택한 분께 근무를 제안했어요',
      );
    }
  }
}
