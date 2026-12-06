part of 'work_tab.dart';

extension _WorkWeek on _WorkTabState {
  Iterable<BoardJson> weekSlots(BoardJson week) sync* {
    yield* boardRows(week['open']);
    for (final p in boardRows(week['people'])) {
      final days = p['days'] as List;
      for (var i = 0; i < days.length; i++) {
        for (final s in boardRows(days[i])) {
          yield {
            ...s,
            'name': p['name'],
            'staff_id': p['staff_id'],
            'date': dateAt(i),
            'wage': p['wage'],
          };
        }
      }
    }
  }

  List<Widget> weekSections(
    BoardJson week,
    List<BoardJson> sites,
    List<BoardJson> shifts,
  ) {
    final people = boardRows(week['people']),
        open = boardRows(week['open']),
        slots = weekSlots(week).toList();
    final bySite = sites.length > 1 && weekBySite;
    Widget block(
      String label,
      VoidCallback tap, {
      int? color,
      bool vacant = false,
    }) => Padding(
      padding: const EdgeInsets.all(2),
      child: CustomPaint(
        foregroundPainter:
            vacant ? const WorkDashedBorder(AppColors.badgeUrgent) : null,
        child: Material(
          color:
              vacant
                  ? AppColors.warningLight
                  : color == null
                  ? AppColors.bgSoft
                  : workFills[color % 4],
          borderRadius: BorderRadius.circular(AppRadius.xs),
          child: InkWell(
            onTap: tap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.center,
              padding: const EdgeInsets.all(3),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: AppTextStyles.captionBold.copyWith(
                  color:
                      vacant
                          ? AppColors.warningDark
                          : color == null
                          ? AppColors.primaryDark
                          : workColors[color % 4],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    TableRow row(String name, Widget Function(int i) cell) => TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.all(6),
          child: Text(name, style: AppTextStyles.body2),
        ),
        for (var i = 0; i < 7; i++) cell(i),
      ],
    );
    Widget slotBlock(BoardJson s) {
      final site = sites.where((x) => x['id'] == s['site_id']).firstOrNull;
      final role = s['role'];
      return block(
        [
          '${s['start']}–${s['end']}',
          if (sites.length > 1) site?['name'] ?? '' else if (role != null) role,
        ].join('\n'),
        () => run(() => slotMenu(s, week, sites)),
        color:
            sites.length > 1
                ? (site?['color_idx'] ?? 0)
                : switch (role) {
                  '주방' => 2,
                  '마감' => 1,
                  _ => 0,
                },
      );
    }

    return [
      if (sites.length > 1) toggle(bySite, changeWeekView),
      _card([
        _heading(weekOffset == 0 ? '이번 주 근무표' : '근무표'),
        weekPicker(),
        if (week.isEmpty)
          const Text('아직 근무표가 없어요.')
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              columnWidths: const {0: FixedColumnWidth(68)},
              defaultColumnWidth: FixedColumnWidth(
                ((MediaQuery.sizeOf(context).width - 120) / 7)
                    .clamp(
                      44.0 * MediaQuery.textScalerOf(context).scale(1),
                      88.0,
                    )
                    .toDouble(),
              ),
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              border: const TableBorder(
                horizontalInside: BorderSide(color: AppColors.border),
              ),
              children: [
                row(
                  '',
                  (i) => Center(
                    child: Text(
                      "${'월화수목금토일'[i]} ${DateTime.parse(dateAt(i)).day}",
                      style: AppTextStyles.captionBold,
                    ),
                  ),
                ),
                row(
                  '빈자리',
                  (i) => Column(
                    children: [
                      for (final s in open.where((s) => s['date'] == dateAt(i)))
                        block(
                          '${s['start']}–${s['end']}\n채우기',
                          () => run(() => fill(s, week, sites)),
                          vacant: true,
                        ),
                    ],
                  ),
                ),
                if (bySite)
                  for (final site in sites)
                    row(site['name'], (i) {
                      final date = dateAt(i);
                      final summary =
                          boardRows(week['site_days'])
                              .where(
                                (s) =>
                                    s['site_id'] == site['id'] &&
                                    s['date'] == date,
                              )
                              .firstOrNull;
                      if (summary == null) {
                        return block(
                          '+',
                          () => run(
                            () => editSlot({
                              'date': date,
                              'site_id': site['id'],
                            }, sites),
                          ),
                        );
                      }
                      final short = summary['need'] > summary['filled'];
                      return block(
                        "${summary['filled']}/${summary['need']}\n${short ? '모자람' : '다 참'}",
                        () => run(() async {
                          final matches =
                              slots
                                  .where(
                                    (s) =>
                                        s['site_id'] == site['id'] &&
                                        s['date'] == date &&
                                        (!short || s['assignment_id'] == null),
                                  )
                                  .toList();
                          final s = await chooseSlot(matches);
                          if (s == null || !mounted) return;
                          if (short) {
                            await fill(s, week, sites);
                          } else {
                            await slotMenu(s, week, sites);
                          }
                        }),
                        color: site['color_idx'],
                        vacant: short,
                      );
                    })
                else
                  for (final p in people)
                    row("${p['name']}\n주 ${p['hours_planned'] ?? p['hours']}시간", (i) {
                      final matches = slots.where(
                        (s) =>
                            s['date'] == dateAt(i) &&
                            s['staff_id'] == p['staff_id'],
                      );
                      if (matches.isEmpty) {
                        return block(
                          '+',
                          () => run(
                            () => editSlot({
                              'date': dateAt(i),
                              'staff_id': p['staff_id'],
                              'name': p['name'],
                              'wage': p['wage'],
                            }, sites),
                          ),
                        );
                      }
                      return Column(children: matches.map(slotBlock).toList());
                    }),
                row('인건비', (i) {
                  final rows = shifts.where((s) => s['work_ymd'] == dateAt(i));
                  final bases =
                      rows.map(confirmedBase).whereType<int>().toList();
                  return Text(
                    [
                      bases.isEmpty
                          ? '—'
                          : _won(bases.fold<int>(0, (a, b) => a + b)),
                      if (bases.length < rows.length)
                        '계산 안 된 ${rows.length - bases.length}건',
                    ].join('\n'),
                    style: AppTextStyles.caption,
                  );
                }),
              ],
            ),
          ),
      ]),
      if (week.isNotEmpty)
        TextButton(
          onPressed:
              () => run(
                () => editSlot({
                  'date': weekOffset == 0 ? ariYmd(day) : dateAt(0),
                }, sites),
              ),
          child: const Text('근무 추가'),
        ),
    ];
  }
}
