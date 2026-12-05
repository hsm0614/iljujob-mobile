// ════════════════════════════════════════════════════════
//  공용 날짜·시간 선택 시트
//
//  공고 등록 퍼널에 피커가 4종(TableCalendar 시트 / Material showDatePicker /
//  TimePickerSpinner 시트 / Material showTimePicker)으로 섞여 있어서,
//  같은 흐름 안에서 사용자가 서로 다른 인터랙션을 네 번 배워야 했다.
//  전부 이 파일의 바텀시트로 통일한다.
// ════════════════════════════════════════════════════════

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:table_calendar/table_calendar.dart';

const _blue = AppColors.primary;
const _text = AppColors.textPrimary;


// 머리는 공용 AppSheetHeader, 손잡이·모서리는 테마(#719)
Widget _confirmButton(BuildContext ctx, {required VoidCallback? onPressed}) =>
    SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: AppPrimaryButton(label: '선택 완료', onPressed: onPressed),
      ),
    );

/// 날짜 선택 바텀시트. 취소하면 null.
Future<DateTime?> pickDateSheet(
  BuildContext context, {
  required DateTime firstDate,
  required DateTime lastDate,
  DateTime? initial,
  String title = '날짜 선택',
}) {
  DateTime? selected = initial;
  DateTime focused = initial ?? firstDate;
  if (focused.isBefore(firstDate)) focused = firstDate;

  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, set) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppSheetHeader(title),
                  const SizedBox(height: 4),
                  TableCalendar(
                    locale: 'ko_KR',
                    // 토요일까지 빨강이던 것 — 한국 달력처럼 일요일만
                    weekendDays: const [DateTime.sunday],
                    daysOfWeekStyle: const DaysOfWeekStyle(
                      weekendStyle: TextStyle(color: AppColors.urgentCall),
                    ),
                    focusedDay: focused,
                    firstDay: firstDate,
                    lastDay: lastDate,
                    selectedDayPredicate: (d) => isSameDay(d, selected),
                    onDaySelected:
                        (d, f) => set(() {
                          selected = DateTime(d.year, d.month, d.day);
                          focused = d;
                        }),
                    onPageChanged: (f) => set(() => focused = f),
                    calendarStyle: const CalendarStyle(
                      todayDecoration: BoxDecoration(
                        color: AppColors.primaryLight,
                        shape: BoxShape.circle,
                      ),
                      todayTextStyle: TextStyle(
                        color: _blue,
                        fontWeight: FontWeight.w700,
                      ),
                      selectedDecoration: BoxDecoration(
                        color: _blue,
                        shape: BoxShape.circle,
                      ),
                      selectedTextStyle: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                      weekendTextStyle: TextStyle(color: AppColors.urgentCall),
                    ),
                    headerStyle: const HeaderStyle(
                      formatButtonVisible: false,
                      titleCentered: true,
                      titleTextStyle: TextStyle(
                        fontSize: AppFontSize.body1,
                        fontWeight: FontWeight.w700,
                        color: _text,
                      ),
                    ),
                  ),
                  _confirmButton(
                    ctx,
                    onPressed:
                        selected == null
                            ? null
                            : () => Navigator.pop(ctx, selected),
                  ),
                ],
              ),
        ),
  );
}

/// 여러 날 고르기 — 누를 때마다 넣고 빼기(최대 [max]일). 처음 고른 날은 [initial]. 닫으면 null.
/// 단일 시트는 다른 날을 누르면 앞서 고른 날이 바뀌어, 여러 날 제안(묶음 2b)에서 7일을 8일로 갈아 끼웠다(12-05 시험).
Future<List<DateTime>?> pickDatesSheet(
  BuildContext context, {
  required DateTime firstDate,
  required DateTime lastDate,
  List<DateTime> initial = const [],
  int max = 14,
  String title = '날짜 선택',
}) {
  DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
  final picked = {for (final d in initial) day(d)};
  DateTime focused = picked.isEmpty ? firstDate : (picked.toList()..sort()).last;
  if (focused.isBefore(firstDate)) focused = firstDate;
  if (focused.isAfter(lastDate)) focused = lastDate;

  return showModalBottomSheet<List<DateTime>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, set) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppSheetHeader(title),
                  Text(
                    '${picked.length}/$max일 · 날짜를 누르면 넣고 빼요',
                    style: const TextStyle(fontSize: AppFontSize.body2, color: AppColors.textSecondary),
                  ),
                  TableCalendar(
                    locale: 'ko_KR',
                    weekendDays: const [DateTime.sunday],
                    daysOfWeekStyle: const DaysOfWeekStyle(
                      weekendStyle: TextStyle(color: AppColors.urgentCall),
                    ),
                    focusedDay: focused,
                    firstDay: firstDate,
                    lastDay: lastDate,
                    selectedDayPredicate: (d) => picked.contains(day(d)),
                    onDaySelected:
                        (d, f) => set(() {
                          focused = d;
                          if (!picked.remove(day(d)) && picked.length < max) picked.add(day(d));
                        }),
                    onPageChanged: (f) => set(() => focused = f),
                    calendarStyle: const CalendarStyle(
                      todayDecoration: BoxDecoration(color: AppColors.primaryLight, shape: BoxShape.circle),
                      todayTextStyle: TextStyle(color: _blue, fontWeight: FontWeight.w700),
                      selectedDecoration: BoxDecoration(color: _blue, shape: BoxShape.circle),
                      selectedTextStyle: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                      weekendTextStyle: TextStyle(color: AppColors.urgentCall),
                    ),
                    headerStyle: const HeaderStyle(
                      formatButtonVisible: false,
                      titleCentered: true,
                      titleTextStyle: TextStyle(fontSize: AppFontSize.body1, fontWeight: FontWeight.w700, color: _text),
                    ),
                  ),
                  _confirmButton(
                    ctx,
                    onPressed: picked.isEmpty ? null : () => Navigator.pop(ctx, picked.toList()..sort()),
                  ),
                ],
              ),
        ),
  );
}

/// 단일 시각 선택 바텀시트. 취소하면 null.
/// 근무 시간(시작~종료 범위)은 post_job_form의 전용 시트를 쓴다.
Future<TimeOfDay?> pickTimeSheet(
  BuildContext context, {
  TimeOfDay? initial,
  String title = '시간 선택',
}) {
  // 스피너가 10분 간격이라 초기값도 맞춰준다.
  TimeOfDay align10(TimeOfDay t) {
    int m = ((t.minute + 5) ~/ 10) * 10;
    int h = t.hour;
    if (m == 60) {
      m = 0;
      h = (h + 1) % 24;
    }
    return TimeOfDay(hour: h, minute: m);
  }

  TimeOfDay picked = align10(initial ?? const TimeOfDay(hour: 9, minute: 0));

  return showModalBottomSheet<TimeOfDay>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, set) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppSheetHeader(title),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 200,
                    child: KoTimeWheel(
                      hour: picked.hour,
                      minute: picked.minute,
                      onTimeChange:
                          (dt) => set(
                            () => picked = align10(TimeOfDay.fromDateTime(dt)),
                          ),
                    ),
                  ),
                  _confirmButton(
                    ctx,
                    onPressed: () => Navigator.pop(ctx, picked),
                  ),
                ],
              ),
        ),
  );
}

/// 근무 시간(시작~종료) 시트 — 공고 작성·수정 공용(따로 두 벌이던 것, #719). 닫으면 null.
/// 종료가 시작보다 이르거나 같으면 익일로 읽는다. 시작과 종료가 같으면 알리고 닫지 않는다.
Future<(TimeOfDay, TimeOfDay)?> pickTimeRangeSheet(
  BuildContext context, {
  required TimeOfDay start,
  required TimeOfDay end,
}) {
  TimeOfDay align10(TimeOfDay t) {
    int m = ((t.minute + 5) ~/ 10) * 10;
    int h = t.hour;
    if (m == 60) {
      m = 0;
      h = (h + 1) % 24;
    }
    return TimeOfDay(hour: h, minute: m);
  }

  int toMin(TimeOfDay t) => t.hour * 60 + t.minute;
  String fmt12(TimeOfDay t) =>
      '${t.period == DayPeriod.am ? '오전' : '오후'} ${t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod}:${t.minute.toString().padLeft(2, '0')}';
  String dur(TimeOfDay s, TimeOfDay e) {
    var d = toMin(e) - toMin(s);
    if (d <= 0) d += 1440;
    final h = d ~/ 60, m = d % 60;
    return h == 0 ? '$m분' : m == 0 ? '$h시간' : '$h시간 $m분';
  }

  var s = align10(start);
  var e = align10(end);
  const label = TextStyle(fontSize: AppFontSize.body1, fontWeight: FontWeight.w700, color: _text);

  return showModalBottomSheet<(TimeOfDay, TimeOfDay)>(
    context: context,
    isScrollControlled: true,
    enableDrag: false, // 휠을 돌리다 시트가 내려가지 않게 — 닫기는 X
    useSafeArea: true,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, set) => FractionallySizedBox(
                heightFactor: 0.85,
                child: Column(
                  children: [
                    const AppSheetHeader('근무 시간 설정'),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.bgMuted,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${fmt12(s)} ~ ${toMin(e) <= toMin(s) ? '익일 ' : ''}${fmt12(e)}',
                              style: AppTextStyles.h3,
                            ),
                            const SizedBox(height: 2),
                            Text('총 근무시간 ${dur(s, e)}', style: AppTextStyles.body2),
                          ],
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                        child: LayoutBuilder(
                          builder: (ctx, box) {
                            final each = ((box.maxHeight - 96) / 2).clamp(120.0, double.infinity);
                            final content = Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text('시작 시간', style: label),
                                const SizedBox(height: 8),
                                SizedBox(
                                  height: each,
                                  child: KoTimeWheel(
                                    key: const ValueKey('s'),
                                    hour: s.hour,
                                    minute: s.minute,
                                    onTimeChange: (dt) => set(() => s = align10(TimeOfDay.fromDateTime(dt))),
                                  ),
                                ),
                                const SizedBox(height: 20),
                                const Text('종료 시간', style: label),
                                const SizedBox(height: 8),
                                SizedBox(
                                  height: each,
                                  child: KoTimeWheel(
                                    key: const ValueKey('e'),
                                    hour: e.hour,
                                    minute: e.minute,
                                    onTimeChange: (dt) => set(() => e = align10(TimeOfDay.fromDateTime(dt))),
                                  ),
                                ),
                              ],
                            );
                            return each * 2 + 96 > box.maxHeight
                                ? SingleChildScrollView(physics: const ClampingScrollPhysics(), child: content)
                                : content;
                          },
                        ),
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                        child: AppPrimaryButton(
                          label: '확인',
                          onPressed: () {
                            if (toMin(s) == toMin(e)) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                const SnackBar(content: Text('시작 시간과 종료 시간이 같아요.')),
                              );
                              return;
                            }
                            Navigator.pop(ctx, (s, e));
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ),
  );
}

/// 10분 단위 시간 바퀴. 오전/오후를 한국어로 보여준다
/// (time_picker_spinner는 'AM/PM' 영어가 패키지에 고정돼 있었다).
class KoTimeWheel extends StatelessWidget {
  final int hour;
  final int minute;
  final ValueChanged<DateTime> onTimeChange;
  const KoTimeWheel({
    super.key,
    required this.hour,
    required this.minute,
    required this.onTimeChange,
  });

  @override
  Widget build(BuildContext context) => CupertinoTheme(
    data: const CupertinoThemeData(
      textTheme: CupertinoTextThemeData(
        dateTimePickerTextStyle: TextStyle(
          fontSize: AppFontSize.buttonLg,
          color: AppColors.textPrimary,
        ),
      ),
    ),
    child: CupertinoDatePicker(
      mode: CupertinoDatePickerMode.time,
      minuteInterval: 10,
      // 간격에 안 맞는 초기값(09:15 등)이면 CupertinoDatePicker가 assert로 죽는다
      initialDateTime: DateTime(2000, 1, 1, hour, (minute ~/ 10) * 10),
      onDateTimeChanged: onTimeChange,
    ),
  );
}
