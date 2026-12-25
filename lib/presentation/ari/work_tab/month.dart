part of 'work_tab.dart';

extension _WorkMonth on _WorkTabState {
  DateTime get shownMonth => DateTime.utc(day.year, day.month + monthOffset);
  DateTime get gridStart =>
      shownMonth.subtract(Duration(days: shownMonth.weekday - 1));

  List<BoardJson> monthSlots(BoardJson data) {
    final all = <BoardJson>[];
    for (var w = 0; w < 6; w++) {
      final week = data['month$w'] as BoardJson?;
      if (week == null) continue;
      final monday = gridStart.add(Duration(days: w * 7));
      all.addAll(boardRows(week['open']));
      for (final p in boardRows(week['people'])) {
        final days = p['days'] as List? ?? [];
        for (var i = 0; i < days.length; i++) {
          for (final s in boardRows(days[i])) {
            all.add({
              ...s,
              'name': p['name'],
              'staff_id': p['staff_id'],
              'staff_status': p['staff_status'],
              'date': ariYmd(monday.add(Duration(days: i))),
              'wage': p['wage'],
            });
          }
        }
      }
    }
    return all;
  }

  int monthUnpublished(BoardJson data) {
    var count = 0;
    for (var w = 0; w < 6; w++) {
      count +=
          ((data['month$w'] as BoardJson?)?['unpublished'] as num?)?.toInt() ??
          0;
    }
    return count;
  }

  Future<BoardJson> publishMonth(BoardJson data) async {
    final shares = <BoardJson>[];
    var published = 0;
    for (var w = 0; w < 6; w++) {
      final week = data['month$w'] as BoardJson?;
      if (((week?['unpublished'] as num?)?.toInt() ?? 0) == 0) continue;
      final result = await api.publish(
        ariYmd(gridStart.add(Duration(days: w * 7))),
      );
      published += (result['published'] as num?)?.toInt() ?? 0;
      shares.addAll(boardRows(result['link_shares']));
    }
    return {'published': published, 'link_shares': shares};
  }

  List<BoardJson> _slotsOn(List<BoardJson> slots, DateTime date) {
    final ymd = ariYmd(date);
    return slots
        .where(
          (s) =>
              s['date'] == ymd &&
              (selectedSite == null || s['site_id'] == selectedSite),
        )
        .toList();
  }

  List<Widget> monthSections(BoardJson data, List<BoardJson> sites) {
    monthData = data;
    final slots = monthSlots(data);
    final staff = boardRows(data['staff']?['staff']);
    final start = gridStart;
    final vacant =
        slots
            .where(
              (s) =>
                  s['staff_id'] == null &&
                  s['date'].toString().startsWith(
                    ariYmd(shownMonth).substring(0, 7),
                  ) &&
                  (selectedSite == null || s['site_id'] == selectedSite),
            )
            .toList()
          ..sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
    final firstVacant = vacant.firstOrNull;
    final rows = <Widget>[
      for (var week = 0; week < 6; week++)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: _monthDay(
                  start.add(Duration(days: week * 7 + i)),
                  slots,
                  sites,
                  staff,
                ),
              ),
          ],
        ),
    ];
    final noRecord = boardRows(data['records']?['rows']).where(_needsCheck).length;
    final todaySlots = _slotsOn(slots, day).toList();
    final todayPeople = {for (final s in todaySlots) if (s['staff_id'] != null) s['staff_id']};
    final bySite = <String, Set<Object?>>{};
    for (final s in todaySlots) {
      if (s['staff_id'] == null) continue;
      final site = sites.where((x) => x['id'] == s['site_id']).firstOrNull?['name'] ?? '현장 미정';
      bySite.putIfAbsent('$site', () => {}).add(s['staff_id']);
    }
    return [
      if (todaySlots.isNotEmpty) ...[
        InkWell(
          key: const ValueKey('work-today-summary'),
          onTap: () => _daySheet(day, todaySlots, sites, staff),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: '오늘 ${todayPeople.length}명', style: AppTextStyles.h3),
                      if (todaySlots.any((s) => s['staff_id'] == null))
                        TextSpan(text: '  빈자리 ${todaySlots.where((s) => s['staff_id'] == null).length}곳', style: KitText.name.copyWith(color: const Color(0xFFB45309))),
                    ]),
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.textTertiary),
              ],
            ),
          ),
        ),
        // 현장마다 몇 명 — 누르면 그 현장만. 이름이 길어도 인원은 잘리지 않는다
        if (selectedSite == null && sites.length > 1)
          SingleChildScrollView(
            key: const ValueKey('work-today-sites'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              spacing: 6,
              children: [
                for (final e in bySite.entries)
                  AppFilterPill('${e.key} ${e.value.length}명', selected: false, onTap: () {
                    final id = sites.where((x) => x['name'] == e.key).firstOrNull?['id'];
                    if (id is! int) return;
                    selectedSite = id;
                    refresh();
                  }),
              ],
            ),
          ),
      ],
      // 확인할 것 둘은 한 줄에 — 작은 폰 첫 화면에 달력이 남게
      if (noRecord > 0 || firstVacant != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            spacing: 8,
            children: [
              if (noRecord > 0) _strip('work-missing-strip', '기록 확인 $noRecord건', () => goTab(1)),
              if (firstVacant != null)
                _strip('work-vacant-strip', '${_shortDay(firstVacant['date'])} 빈자리 ${vacant.length}곳', () {
                  final d = DateTime.parse('${firstVacant['date']}');
                  _daySheet(d, _slotsOn(slots, d), sites, staff);
                }),
            ],
          ),
        ),
      Row(
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Center(
                child: Text(
                  '월화수목금토일'[i],
                  style: KitText.meta.copyWith(
                    color: i == 6 ? AppColors.error : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
      ...rows,
    ];
  }

  Widget _strip(String key, String text, VoidCallback onTap) => Expanded(
    child: InkWell(
      key: ValueKey(key),
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: const Color(0xFFFDF1DF), borderRadius: BorderRadius.circular(10)),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text, maxLines: 1, style: KitText.name.copyWith(color: const Color(0xFFB45309))),
        ),
      ),
    ),
  );

  Widget _monthDay(
    DateTime date,
    List<BoardJson> slots,
    List<BoardJson> sites,
    List<BoardJson> staff,
  ) {
    final ymd = ariYmd(date);
    final matches = _slotsOn(slots, date);
    final inMonth = date.month == shownMonth.month;
    final today = ymd == ariYmd(day);
    final numColor =
        today
            ? Colors.white
            : !inMonth
            ? AppColors.textDisabled
            : date.weekday == 7
            ? AppColors.error
            : AppColors.textPrimary;
    return InkWell(
      key: ValueKey('work-day-$ymd'),
      onTap: () => _daySheet(date, matches, sites, staff),
      child: Container(
        constraints: const BoxConstraints(minHeight: 104),
        padding: const EdgeInsets.fromLTRB(1.5, 4, 1.5, 4),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.borderSub)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: today ? AppColors.primaryDark : null,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '${date.day}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: numColor,
                  ),
                ),
              ),
            ),
            for (final s in matches.take(2))
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child:
                    s['staff_id'] == null
                        ? CustomPaint(
                          foregroundPainter: const WorkDashedBorder(
                            AppColors.badgeUrgent,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 3,
                              vertical: 1,
                            ),
                            child: const Text(
                              '빈자리',
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.clip,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFFB45309),
                                height: 1.3,
                              ),
                            ),
                          ),
                        )
                        : dimIfPast(
                          s,
                          AppPersonChip(
                            s['name']?.toString() ?? '',
                            id: s['staff_id'],
                            dense: true,
                          ),
                        ),
              ),
            if (matches.length > 2)
              Padding(
                padding: const EdgeInsets.only(top: 2, left: 2),
                child: Text(
                  '+${matches.length - 2}',
                  style: KitText.meta.copyWith(fontSize: 11),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _chooseSite(List<BoardJson> sites) async {
    final choice = await showModalBottomSheet<int?>(
      context: context,
      builder:
          (ctx) => AppSheetFrame(
            title: '업장 고르기',
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppRow(title: '모든 현장', onTap: () => Navigator.pop(ctx, -1)),
                for (final s in sites)
                  AppRow(
                    title: '${s['name']}',
                    divider: true,
                    onTap: () => Navigator.pop(ctx, s['id']),
                  ),
              ],
            ),
          ),
    );
    if (choice != null) {
      selectedSite = choice == -1 ? null : choice;
      refresh();
    }
  }

  double _slotHours(BoardJson s) {
    double t(Object? v) {
      final p = '$v'.split(':');
      if (p.length < 2) return 0;
      return (int.tryParse(p[0]) ?? 0) + (int.tryParse(p[1]) ?? 0) / 60;
    }

    var h = t(s['end']) - t(s['start']);
    if (h < 0) h += 24;
    return h;
  }

  String _hoursText(double h) =>
      h == h.roundToDouble() ? '${h.round()}' : h.toStringAsFixed(1);

  Future<void> _daySheet(
    DateTime date,
    List<BoardJson> slots,
    List<BoardJson> sites,
    List<BoardJson> staff,
  ) async {
    final ymd = ariYmd(date);
    // 하루 보기는 안 막는다 — 급여 참고가 구독 범위(402)면 금액만 빼고 연다
    final pay = await api.pay(ymd, ymd, false, selectedSite).catchError((Object _) => <String, dynamic>{}, test: (e) => e is WorkTabPaid);
    if (!mounted) return;
    // 고른 현장 금액이라고 서버가 답했을 때만
    final total = selectedSite == null || pay['site_id'] == selectedSite ? (pay['total'] as num?) ?? 0 : 0;
    final hours = slots.fold<double>(0, (a, s) => a + _slotHours(s));
    void move(BuildContext ctx, int delta) {
      final next = date.add(Duration(days: delta));
      Navigator.pop(ctx);
      _daySheet(
        next,
        _slotsOn(monthSlots(monthData ?? {}), next),
        sites,
        staff,
      );
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder:
          (ctx) => AppSheetFrame(
            closeButton: false,
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: '전날',
                      onPressed: () => move(ctx, -1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Text(
                        '${date.month}월 ${date.day}일 ${'월화수목금토일'[date.weekday - 1]}',
                        textAlign: TextAlign.center,
                        style: AppTextStyles.h2,
                      ),
                    ),
                    IconButton(
                      tooltip: '다음날',
                      onPressed: () => move(ctx, 1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('${_hoursText(hours)}시간 예정', style: KitText.big),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: AppStatusChip(
                    total > 0 ? '기본급 참고 ${_won(total)}' : '기본급 참고 · 계산 전',
                  ),
                ),
                const SizedBox(height: 8),
                if (slots.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('이날 근무가 없어요.', style: KitText.meta),
                  ),
                for (var i = 0; i < slots.length; i++)
                  AppRow(
                    divider: i > 0,
                    leading: dimIfPast(
                      slots[i],
                      AppPersonDot(
                        id: slots[i]['staff_id'],
                        name: slots[i]['name']?.toString(),
                      ),
                    ),
                    title: slots[i]['name']?.toString() ?? '빈자리',
                    titleColor: pastStaff(slots[i]) ? AppColors.textSecondary : null,
                    subtitle:
                        '${slots[i]['start']} – ${slots[i]['end']}${slots[i]['kind'] == null || '${slots[i]['kind']}'.isEmpty ? '' : ' · ${slots[i]['kind']}'}',
                    trailing: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${_hoursText(_slotHours(slots[i]))}시간',
                          style: KitText.value,
                        ),
                        Text(
                          slots[i]['staff_id'] == null ? '비어 있음' : '예정',
                          style: KitText.meta,
                        ),
                      ],
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      run(() => slotMenu(slots[i], dataWeekFor(date), sites));
                    },
                  ),
                const SizedBox(height: 12),
                AppPrimaryButton(
                  label: '이날 근무 넣기',
                  onPressed: () {
                    Navigator.pop(ctx);
                    run(
                      () => editSlot({
                        'date': ymd,
                        if (staff.isNotEmpty) 'staff_id': staff.first['id'],
                        if (staff.isNotEmpty) 'name': staff.first['name'],
                      }, sites),
                    );
                  },
                ),
              ],
            ),
          ),
    );
  }

  BoardJson dataWeekFor(DateTime date) {
    final index = date.difference(gridStart).inDays ~/ 7;
    return (monthData?['month$index'] as BoardJson?) ?? {};
  }
}
