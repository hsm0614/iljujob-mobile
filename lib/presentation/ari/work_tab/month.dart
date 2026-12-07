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

  List<Widget> monthSections(BoardJson data, List<BoardJson> sites) {
    monthData = data;
    final slots = monthSlots(data);
    final staff = boardRows(data['staff']?['staff']);
    final start = gridStart;
    final rows = <Widget>[];
    for (var week = 0; week < 6; week++) {
      rows.add(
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
      );
    }
    return [
      _card([
        Row(
          children: [
            IconButton(
              tooltip: '이전 달',
              onPressed: () {
                monthOffset--;
                refresh();
              },
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                '${shownMonth.year}년 ${shownMonth.month}월',
                textAlign: TextAlign.center,
                style: AppTextStyles.h3,
              ),
            ),
            IconButton(
              tooltip: '다음 달',
              onPressed: () {
                monthOffset++;
                refresh();
              },
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        OutlinedButton(
          style: _borderButton,
          onPressed:
              () => run(() async {
                final target = ariYmd(shownMonth);
                final source = ariYmd(
                  DateTime.utc(shownMonth.year, shownMonth.month - 1),
                );
                final ok = await showAppSheet(
                  context,
                  title: '지난달 그대로 복사',
                  message:
                      '지난달 근무를 ${shownMonth.month}월로 복사할까요? 이미 있는 근무는 건너뛰어요.',
                  confirmLabel: '복사하기',
                  cancelLabel: '취소',
                );
                if (!ok) return;
                final result = await api.copySlots(source, target, 'month');
                if (mounted)
                  notice(
                    '${result['created'] ?? 0}개 복사했어요 · ${result['skipped'] ?? 0}개 건너뛰었어요',
                  );
              }),
          child: const Text('지난달 그대로 복사'),
        ),
        if (sites.length > 1)
          TextButton(
            onPressed: () => _chooseSite(sites),
            child: Text(
              '${sites.where((s) => s['id'] == selectedSite).firstOrNull?['name'] ?? '모든 업장'} ▾',
            ),
          ),
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Center(
                  child: Text(
                    '월화수목금토일'[i],
                    style: AppTextStyles.captionBold.copyWith(
                      color: i == 6 ? AppColors.error : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
        ...rows,
      ]),
      AppPrimaryButton(
        label: '근무 넣기',
        onPressed:
            () => run(
              () => editSlot({
                'date': ariYmd(day),
                if (staff.isNotEmpty) 'staff_id': staff.first['id'],
                if (staff.isNotEmpty) 'name': staff.first['name'],
              }, sites),
            ),
      ),
    ];
  }

  Widget _monthDay(
    DateTime date,
    List<BoardJson> slots,
    List<BoardJson> sites,
    List<BoardJson> staff,
  ) {
    final ymd = ariYmd(date);
    final matches =
        slots
            .where(
              (s) =>
                  s['date'] == ymd &&
                  (selectedSite == null || s['site_id'] == selectedSite),
            )
            .toList();
    final inMonth = date.month == shownMonth.month;
    final today = ymd == ariYmd(day);
    return InkWell(
      key: ValueKey('work-day-$ymd'),
      onTap: () => _daySheet(date, matches, sites, staff),
      child: Container(
        constraints: const BoxConstraints(minHeight: 82),
        margin: const EdgeInsets.only(top: 2, right: 1),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        color: today ? AppColors.primaryLight : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${date.day}',
              textAlign: TextAlign.center,
              style: AppTextStyles.captionBold.copyWith(
                color:
                    !inMonth
                        ? AppColors.textTertiary
                        : date.weekday == 7
                        ? AppColors.error
                        : AppColors.textPrimary,
              ),
            ),
            for (final s in matches.take(2))
              Container(
                margin: const EdgeInsets.only(top: 2),
                padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
                color:
                    s['staff_id'] == null
                        ? AppColors.warningLight
                        : workFills[((s['staff_id'] as num?)?.toInt() ?? 0) %
                            4],
                child: Text(
                  s['name']?.toString() ?? '빈자리',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.caption.copyWith(
                    color:
                        s['staff_id'] == null
                            ? AppColors.warningDark
                            : workColors[((s['staff_id'] as num?)?.toInt() ??
                                    0) %
                                4],
                  ),
                ),
              ),
            if (matches.length > 2)
              Text(
                '+${matches.length - 2}',
                textAlign: TextAlign.center,
                style: AppTextStyles.caption,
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
                ListTile(
                  title: const Text('모든 업장'),
                  onTap: () => Navigator.pop(ctx, -1),
                ),
                for (final s in sites)
                  ListTile(
                    title: Text(s['name']),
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

  Future<void> _daySheet(
    DateTime date,
    List<BoardJson> slots,
    List<BoardJson> sites,
    List<BoardJson> staff,
  ) async {
    final ymd = ariYmd(date);
    final pay = await api.pay(ymd, ymd, false);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder:
          (ctx) => AppSheetFrame(
            title: '${date.month}월 ${date.day}일 근무',
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '기본급 참고 ${_won((pay['total'] as num?) ?? 0)}',
                  style: AppTextStyles.h2,
                ),
                if (slots.isEmpty) const Text('이날 근무가 없어요.'),
                for (final s in slots)
                  ListTile(
                    title: Text(s['name']?.toString() ?? '빈자리'),
                    subtitle: Text(
                      '${s['start']}–${s['end']}${s['kind'] == null || '${s['kind']}'.isEmpty ? '' : ' · ${s['kind']}'}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.pop(ctx);
                      run(() => slotMenu(s, dataWeekFor(date), sites));
                    },
                  ),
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
