part of 'work_tab.dart';

enum _FillAction { ask, post, edit }

/// 사용자에게 보이는 날짜는 '12월 7일'(2026-12-07 꼴 금지).
String _actionDay(Object? ymd) {
  final d = DateTime.tryParse('$ymd');
  return d == null ? '$ymd' : '${d.month}월 ${d.day}일';
}

extension _WorkActions on _WorkTabState {
  Future<TimeOfDay?> _numberTime(BuildContext ctx, TimeOfDay initial) async {
    var hour = initial.hour.toString().padLeft(2, '0');
    var minute = initial.minute.toString().padLeft(2, '0');
    return showModalBottomSheet<TimeOfDay>(
      context: ctx,
      isScrollControlled: true,
      builder:
          (sheet) => AppSheetFrame(
            title: '시간 고르기',
            body: Row(
              children: [
                Expanded(
                  child: TextField(
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(2),
                    ],
                    decoration: const InputDecoration(labelText: '시'),
                    controller: TextEditingController(text: hour),
                    onChanged: (v) => hour = v,
                  ),
                ),
                const Text(' : '),
                Expanded(
                  child: TextField(
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(2),
                    ],
                    decoration: const InputDecoration(labelText: '분'),
                    controller: TextEditingController(text: minute),
                    onChanged: (v) => minute = v,
                  ),
                ),
              ],
            ),
            bottom: AppSheetFrame.actions(
              confirmLabel: '고르기',
              onConfirm: () {
                final h = int.tryParse(hour), m = int.tryParse(minute);
                if (h == null || h > 23 || m == null || m > 59) {
                  ScaffoldMessenger.of(sheet).showSnackBar(
                    const SnackBar(content: Text('시간은 0~23시, 0~59분으로 적어 주세요.')),
                  );
                  return;
                }
                Navigator.pop(sheet, TimeOfDay(hour: h, minute: m));
              },
            ),
          ),
    );
  }

  Future<BoardJson?> chooseSlot(List<BoardJson> slots) async {
    if (slots.length < 2) return slots.firstOrNull;
    return showModalBottomSheet<BoardJson>(
      context: context,
      builder:
          (ctx) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              children: [
                for (final s in slots)
                  AppRow(
                    leading: AppPersonDot(
                      id: s['staff_id'],
                      name: '${s['name'] ?? ''}',
                    ),
                    title: "${s['name'] ?? '빈자리'} · ${_actionDay(s['date'])}",
                    subtitle: "${s['start']}–${s['end']}",
                    chevron: true,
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
      ('고치기', Icons.edit_outlined, '출근·퇴근 시간을 고쳐요'),
      ('복사하기', Icons.content_copy_outlined, '다른 날짜에 같은 근무를 넣어요'),
      ('대타 구하기', Icons.swap_horiz_rounded, '내 사람에게 먼저 물어봐요'),
      ('메모 남기기', Icons.sticky_note_2_outlined, '직원과 볼 메모를 적어요'),
      // 근무표(매주 반복)로 생긴 칸이고 아직 출퇴근 기록이 없을 때만 — 그날만 쉬기(12-07 아리 창 버튼 이전)
      if (rest) ('이날 쉬는 날로', Icons.event_busy_outlined, '이날만 바꿔요'),
      ('빼기', Icons.remove_circle_outline_rounded, '보내기를 눌러 직원에게 알려요'),
    ];
    final action = await showModalBottomSheet<String>(
      context: context,
      builder:
          (ctx) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AppPersonDot(
                        id: s['staff_id'],
                        name: '${s['name'] ?? ''}',
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          "${s['name'] ?? '빈자리'} · ${_actionDay(s['date'])} ${_timeRange(s)}시",
                          style: KitText.cardTitle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  for (final (label, icon, meta) in items)
                    AppRow(
                      leading: Icon(
                        icon,
                        size: 22,
                        color:
                            label == '빼기'
                                ? AppColors.error
                                : AppColors.textSecondary,
                      ),
                      title: label,
                      subtitle: meta,
                      titleColor: label == '빼기' ? AppColors.error : null,
                      onTap: () => Navigator.pop(ctx, label),
                    ),
                ],
              ),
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

  Future<void> editSlot(
    BoardJson s,
    List<BoardJson> sites, {
    bool wageOnly = false,
  }) async {
    int? wage;
    var start = s['start'] as String? ?? '09:00',
        end = s['end'] as String? ?? '18:00';
    var kind = s['kind']?.toString() ?? '';
    var site = s['site_id'] ?? sites.firstOrNull?['id'];
    final editing = s['slot_id'] != null;
    var repeat = false;
    final selectedDays = <int>{DateTime.parse('${s['date']}').weekday};
    final pickedDates = <String>{'${s['date']}'};
    final staff = boardRows((await api.request('GET', '/staff'))['staff']);
    var selectedStaff = s['staff_id'];
    var memo = '';
    var vacant = false;
    var withMemo = false;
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
                                          if (!editing)
                                            AppFieldGroup(
                                              children: [
                                                AppField(
                                                  label: '날짜',
                                                  value: dateText,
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
                                                  repeat
                                                      ? '− 매주 반복'
                                                      : '+ 매주 반복',
                                                  filled: false,
                                                  onPressed:
                                                      selectedStaff == null
                                                          ? null
                                                          : () => set(
                                                            () =>
                                                                repeat =
                                                                    !repeat,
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
                                            Wrap(
                                              spacing: 6,
                                              children: [
                                                for (var i = 1; i <= 7; i++)
                                                  AppFilterPill(
                                                    '월화수목금토일'[i - 1],
                                                    selected: selectedDays
                                                        .contains(i),
                                                    onTap:
                                                        () => set(() {
                                                          if (!selectedDays.add(
                                                                i,
                                                              ) &&
                                                              (selectedDays
                                                                          .length >
                                                                      1 ||
                                                                  i !=
                                                                      DateTime.parse(
                                                                        '${s['date']}',
                                                                      ).weekday)) {
                                                            selectedDays.remove(
                                                              i,
                                                            );
                                                          }
                                                        }),
                                                  ),
                                              ],
                                            ),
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
                                        label:
                                            editing
                                                ? '저장'
                                                : '${dates.length}일 넣기',
                                        onPressed:
                                            () => Navigator.pop(ctx, true),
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
    if (!save) return;
    if (wageOnly) {
      final amount = wage;
      if (amount == null || amount < 1000 || amount > 1000000) {
        throw AriException('시급은 1,000~1,000,000원으로 적어 주세요.');
      }
      await api.update(s['slot_id'], {'hourly_wage': amount});
      return;
    }
    if (start == end) throw AriException('시작과 끝 시간을 다르게 골라 주세요.');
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
    } else {
      for (final date in pickedDates) {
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
      }
    }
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
                              ? AppColors.primary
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
