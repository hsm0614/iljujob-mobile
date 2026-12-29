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
      // 이 주에 속한 빈자리만 집계한다.
      final from = ariYmd(monday);
      final until = ariYmd(monday.add(const Duration(days: 7)));
      for (final slot in boardRows(week['open'])) {
        final date = '${slot['date']}';
        if (date.compareTo(from) >= 0 && date.compareTo(until) < 0) all.add(slot);
      }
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
    all.sort((a, b) {
      final date = '${a['date']}'.compareTo('${b['date']}');
      if (date != 0) return date;
      final time = '${a['start']}'.compareTo('${b['start']}');
      if (time != 0) return time;
      return '${a['site_id']}'.compareTo('${b['site_id']}');
    });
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

  // 서버의 보내기 단위는 전체 현장 한 주다. 달 경계와 현장 필터를 숨기지 않는다.
  Future<bool> confirmPublishScope(BoardJson data, int count) async {
    final weeks = [
      for (var i = 0; i < 6; i++)
        if (((data['month$i'] as BoardJson?)?['unpublished'] as num? ?? 0) > 0)
          gridStart.add(Duration(days: i * 7)),
    ];
    if (weeks.isEmpty) return false;
    final first = weeks.first;
    final last = weeks.last.add(const Duration(days: 6));
    if (selectedSite == null && first.month == shownMonth.month && last.month == shownMonth.month) return true;
    final range = '${first.month}월 ${first.day}일~${last.month}월 ${last.day}일';
    return showAppSheet(
      context,
      title: selectedSite == null ? '이 기간의 근무를 보낼까요?' : '모든 현장에 보낼까요?',
      message: '${range}의 변경 $count건을 보내요. ${selectedSite == null ? '한 주 단위라 다른 달의 근무도 포함될 수 있어요.' : '선택한 현장 외에 다른 현장도 포함돼요.'}',
      confirmLabel: '전체 전송',
      cancelLabel: '취소',
    );
  }

  Future<BoardJson> publishMonth(BoardJson data) async {
    final start = gridStart;
    final shares = <BoardJson>[];
    var published = 0;
    for (var w = 0; w < 6; w++) {
      final week = data['month$w'] as BoardJson?;
      if (((week?['unpublished'] as num?)?.toInt() ?? 0) == 0) continue;
      final result = await api.publish(
        ariYmd(start.add(Duration(days: w * 7))),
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
                  '${s['date']}'.compareTo(ariYmd(day)) >= 0 &&
                  s['date'].toString().startsWith(
                    ariYmd(shownMonth).substring(0, 7),
                  ) &&
                  (selectedSite == null || s['site_id'] == selectedSite),
            )
            .toList();
    final firstVacant = vacant.firstOrNull;
    final openCount = vacant.where((s) => s['date'] == firstVacant?['date']).length;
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
    final bySite = <int, Set<Object?>>{};
    for (final s in todaySlots) {
      if (s['staff_id'] == null) continue;
      final id = s['site_id'];
      if (id is int) bySite.putIfAbsent(id, () => {}).add(s['staff_id']);
    }
    return [
      if (monthOffset == 0 && todaySlots.isNotEmpty) ...[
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
                      TextSpan(text: '  일정 보기', style: KitText.meta),
                    ]),
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.textTertiary),
              ],
            ),
          ),
        ),
        // 현장마다 몇 명 — 누르면 그 현장만. 이름이 길어도 인원은 잘리지 않는다
        if (selectedSite == null && sites.length > 1 && bySite.isNotEmpty)
          SingleChildScrollView(
            key: const ValueKey('work-today-sites'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              spacing: 6,
              children: [
                for (final site in sites)
                  if (bySite.containsKey(site['id']))
                    AppFilterPill('${site['name']} ${bySite[site['id']]!.length}명', selected: false, onTap: () {
                    selectedSite = site['id'] as int;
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
                _strip('work-vacant-strip', '${_shortDay(firstVacant['date'])} 빈자리 $openCount곳', () {
                  final d = DateTime.parse('${firstVacant['date']}T00:00:00Z');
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
    final people = {for (final s in matches) if (s['staff_id'] != null) s['staff_id']};
    final openings = matches.where((s) => s['staff_id'] == null).length;
    final label = [
      if (today) '오늘',
      '${date.month}월 ${date.day}일',
      if (people.isNotEmpty) '${people.length}명',
      if (openings > 0) '빈자리 $openings곳',
      if (matches.isEmpty) '일정 없음',
    ].join(' ');
    Widget count(String text, {bool vacant = false}) => Container(
      margin: const EdgeInsets.only(top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
      decoration: BoxDecoration(
        color: vacant ? const Color(0xFFFDF1DF) : AppColors.primaryLight,
        borderRadius: BorderRadius.circular(5),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text, style: KitText.label.copyWith(
          color: vacant ? const Color(0xFFA34108) : AppColors.primaryDark,
          fontWeight: FontWeight.w700,
        )),
      ),
    );
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: () => _daySheet(date, matches, sites, staff),
      child: InkWell(
        key: ValueKey('work-day-$ymd'),
        onTap: () => _daySheet(date, matches, sites, staff),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.borderSub)),
          ),
          child: Column(
            children: [
              Container(
                constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                padding: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: today ? AppColors.primaryDark : null,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text('${date.day}', textAlign: TextAlign.center, style: KitText.name.copyWith(
                  color: today ? Colors.white : !inMonth ? AppColors.textTertiary
                      : date.weekday == 7 ? AppColors.error : AppColors.textPrimary,
                )),
              ),
              if (people.isNotEmpty) count('${people.length}명'),
              if (openings > 0) count('빈자리 $openings', vacant: true),
            ],
          ),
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
    final site = selectedSite;
    // 일정은 먼저 열고 급여만 별도로 기다린다. 조회 실패와 계산 전을 구분한다.
    final pay = api.pay(ymd, ymd, false, site).then<BoardJson?>(
      (v) => site == null || v['site_id'] == site ? v : null,
      onError: (Object _) => null,
    );
    final siteNames = {for (final item in sites) item['id']: item['name']};
    String detail(BoardJson slot) {
      final end = '${slot['end']}';
      final overnight = end.compareTo('${slot['start']}') < 0;
      return [
        '${slot['start']} – ${overnight ? '다음 날 ' : ''}$end',
        '${_hoursText(_slotHours(slot))}시간',
        if ('${slot['kind'] ?? ''}'.isNotEmpty) slot['kind'],
      ].join(' · ') + (sites.length > 1 ? '\n${siteNames[slot['site_id']] ?? '현장 미정'}' : '');
    }
    final openings = slots.where((s) => s['staff_id'] == null).length;
    final hours = slots.where((s) => s['staff_id'] != null).fold<double>(0, (a, s) => a + _slotHours(s));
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
                      onPressed: date.isAfter(gridStart) ? () => move(ctx, -1) : null,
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
                      onPressed: date.difference(gridStart).inDays < 41 ? () => move(ctx, 1) : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('배정 ${slots.length - openings}건 · ${_hoursText(hours)}시간', style: AppTextStyles.h3),
                if (openings > 0) Text('빈자리 $openings곳', style: KitText.name.copyWith(color: const Color(0xFFA34108))),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FutureBuilder<BoardJson?>(
                    future: pay,
                    builder: (_, snap) {
                      if (snap.connectionState != ConnectionState.done) {
                        return const Text('기본급 확인 중…', style: KitText.meta);
                      }
                      if (!snap.hasData) return const SizedBox.shrink();
                      final total = (snap.data!['total'] as num?) ?? 0;
                      return AppStatusChip(total > 0 ? '기본급 참고 ${_won(total)}' : '기본급 참고 · 계산 전');
                    },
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
                    subtitle: detail(slots[i]),
                    chevron: true,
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
                        if (site != null) 'site_id': site,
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
