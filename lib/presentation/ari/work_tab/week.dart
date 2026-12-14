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
            'staff_status': p['staff_status'],
            'date': dateAt(i),
            'wage': p['wage'],
          };
        }
      }
    }
  }

  // ignore: unused_element
  List<Widget> weekSections(
    BoardJson week,
    List<BoardJson> sites,
    List<BoardJson> shifts,
  ) {
    final people = boardRows(week['people']),
        open = boardRows(week['open']),
        slots = weekSlots(week).toList();
    final bySite = sites.length > 1 && weekBySite;
    final missing = shifts.where((s) => confirmedBase(s) == null).length;
    Widget block(
      String label,
      VoidCallback tap, {
      Object? color,
      bool vacant = false,
      Key? key,
    }) {
      final pc = color == null ? null : personColor(color, null);
      return Padding(
        padding: const EdgeInsets.all(2),
        child: CustomPaint(
          foregroundPainter:
              vacant ? const WorkDashedBorder(AppColors.badgeUrgent) : null,
          child: Material(
            color:
                vacant
                    ? AppColors.warningLight
                    : color == null
                    ? Colors.transparent
                    : pc!.$2,
            borderRadius: BorderRadius.circular(AppRadius.xs),
            child: InkWell(
              key: key,
              onTap: tap,
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: AppTextStyles.captionBold.copyWith(
                      fontSize: AppFontSize.caption,
                      color:
                          vacant
                              ? AppColors.warningDark
                              : color == null
                              ? AppColors.primaryDark
                              : pc!.$1,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    TableRow row(String name, Widget Function(int i) cell) => TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: KitText.meta.copyWith(fontSize: 11),
          ),
        ),
        for (var i = 0; i < 7; i++) cell(i),
      ],
    );
    Widget slotBlock(BoardJson s) {
      final site = sites.where((x) => x['id'] == s['site_id']).firstOrNull;
      final role = s['role'];
      return block(
        '${_timeRange(s)}${s['kind'] == null || '${s['kind']}'.isEmpty ? '' : '\n${s['kind']}'}',
        () => run(() => slotMenu(s, week, sites)),
        color:
            sites.length > 1
                ? (site?['color_idx'] ?? 0)
                : (s['staff_id'] ??
                    switch (role) {
                      '주방' => 2,
                      '마감' => 1,
                      _ => 0,
                    }),
      );
    }

    final addButton = AppGrayButton(
      label: '근무 추가',
      onPressed:
          () => run(
            () => editSlot({
              'date': weekOffset == 0 ? ariYmd(day) : dateAt(0),
            }, sites),
          ),
    );
    return [
      if (sites.length > 1) toggle(bySite, changeWeekView),
      _card([
        weekPicker(),
        if (slots.isEmpty)
          Text(
            weekOffset == 0 ? '이번 주 근무표가 비어 있어요' : '선택한 주 근무표가 비어 있어요',
            style: KitText.meta,
          ),
        Row(
          children: [
            if (slots.isEmpty ||
                (weekOffset == 0 && slots.length < people.length * 7)) ...[
              Flexible(
                flex: 3,
                child: AppGrayButton(
                  label: '지난주 그대로 복사',
                  onPressed: () => run(() => copyLastWeek(week)),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Flexible(flex: 2, child: addButton),
          ],
        ),
        if (week.isNotEmpty)
          LayoutBuilder(
            builder:
                (context, box) => Table(
                  columnWidths: {0: const FixedColumnWidth(52)},
                  defaultColumnWidth: FixedColumnWidth((box.maxWidth - 52) / 7),
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  border: const TableBorder(
                    horizontalInside: BorderSide(color: AppColors.border),
                  ),
                  children: [
                    row(
                      '',
                      (i) => Center(
                        child: Text(
                          '${'월화수목금토일'[i]}${DateTime.parse(dateAt(i)).day}',
                          maxLines: 1,
                          style: AppTextStyles.captionBold.copyWith(
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                    if (open.isNotEmpty)
                      row(
                        '빈자리',
                        (i) => Column(
                          children: [
                            for (final s in open.where(
                              (s) => s['date'] == dateAt(i),
                            ))
                              block(
                                '채우기',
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
                              '',
                              key: ValueKey('empty-site-${site['id']}-$i'),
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
                                            (!short ||
                                                s['assignment_id'] == null),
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
                        row(
                          "${p['name']}\n주 ${p['hours_planned'] ?? p['hours']}시간",
                          (i) {
                            final matches = slots.where(
                              (s) =>
                                  s['date'] == dateAt(i) &&
                                  s['staff_id'] == p['staff_id'],
                            );
                            if (matches.isEmpty) {
                              return block(
                                '',
                                key: ValueKey(
                                  'empty-staff-${p['staff_id']}-$i',
                                ),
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
                            return Column(
                              children: matches.map(slotBlock).toList(),
                            );
                          },
                        ),
                    row('인건비', (i) {
                      final rows = shifts.where(
                        (s) => s['work_ymd'] == dateAt(i),
                      );
                      final bases =
                          rows.map(confirmedBase).whereType<int>().toList();
                      return FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          bases.isEmpty
                              ? '—'
                              : "${NumberFormat('0.#').format(bases.fold<int>(0, (a, b) => a + b) / 10000)}만",
                          style: AppTextStyles.caption,
                        ),
                      );
                    }),
                  ],
                ),
          ),
        if (missing > 0) Text('계산 안 된 $missing건', style: AppTextStyles.caption),
      ]),
    ];
  }
}
