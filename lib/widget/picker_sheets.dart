// ════════════════════════════════════════════════════════
//  공용 날짜·시간 선택 시트
//
//  공고 등록 퍼널에 피커가 4종(TableCalendar 시트 / Material showDatePicker /
//  TimePickerSpinner 시트 / Material showTimePicker)으로 섞여 있어서,
//  같은 흐름 안에서 사용자가 서로 다른 인터랙션을 네 번 배워야 했다.
//  전부 이 파일의 바텀시트로 통일한다.
// ════════════════════════════════════════════════════════

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:table_calendar/table_calendar.dart';

const _blue = AppColors.primary;
const _text = AppColors.textPrimary;


// 머리는 공용 AppSheetHeader, 손잡이·모서리는 테마(#719)
Widget _confirmButton(BuildContext ctx, {required VoidCallback? onPressed}) =>
    _bottomButton(AppPrimaryButton(height: 48, label: '선택 완료', onPressed: onPressed));

/// B 시트 아래 버튼 줄: 위 6·좌우 20·아래 34(안전영역 포함), 버튼 48.
Widget _bottomButton(Widget button) => SafeArea(
  top: false,
  minimum: const EdgeInsets.only(bottom: 34),
  child: Padding(padding: const EdgeInsets.fromLTRB(20, 6, 20, 0), child: button),
);

/// 시트 높이 최대 85%
BoxConstraints _sheetMax(BuildContext c) => BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.85);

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
    constraints: _sheetMax(context),
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, set) => SingleChildScrollView(
                child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppSheetHandle(),
                  AppSheetHeader(title),
                  const SizedBox(height: 4),
                  TableCalendar(
                    locale: 'ko_KR',
                    // 근무 달력과 같이 월요일부터(12-07 퍼널 — 제안 달력만 일요일 시작이었다)
                    startingDayOfWeek: StartingDayOfWeek.monday,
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
    constraints: _sheetMax(context),
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, set) => SingleChildScrollView(
                child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppSheetHandle(),
                  AppSheetHeader(title),
                  Text(
                    '${picked.length}/$max일 · 날짜를 누르면 넣고 빼요',
                    style: const TextStyle(fontSize: AppFontSize.body2, color: AppColors.textSecondary),
                  ),
                  TableCalendar(
                    locale: 'ko_KR',
                    // 근무 달력과 같이 월요일부터(12-07 퍼널 — 제안 달력만 일요일 시작이었다)
                    startingDayOfWeek: StartingDayOfWeek.monday,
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
        ),
  );
}

/// 숫자판으로 누른 글자 → 시각. '9'→09:00, '18'→18:00, '930'→09:30, '1530'→15:30. 틀리면 null.
TimeOfDay? timeFromDigits(String b) {
  if (b.isEmpty || b.length > 4) return null;
  final n = b.length <= 2 ? int.parse(b) * 100 : int.parse(b);
  final h = n ~/ 100, m = n % 100;
  return h > 23 || m > 59 ? null : TimeOfDay(hour: h, minute: m);
}

/// '15:30' — 24시로만. '오후 22:29'처럼 오전/오후를 붙이면 겹쳐 헷갈렸다(12-07 퍼널 08a).
String koTime(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// 숫자판(1~9 · 지우기 · 0 · 00). 굴림 바퀴 대신 이것 하나로 시간을 넣는다(12-07 v7).
class AppNumberPad extends StatelessWidget {
  final ValueChanged<String> onKey;
  final VoidCallback onBack;
  const AppNumberPad({super.key, required this.onKey, required this.onBack});

  @override
  Widget build(BuildContext context) {
    Widget key(String label, VoidCallback onTap, {String? semantic}) => Expanded(
      child: Semantics(
        button: true,
        label: semantic ?? label,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            height: 54,
            child: Center(
              child: label == '←'
                  ? const Icon(Icons.backspace_outlined, size: 22, color: AppColors.textSecondary)
                  : Text(label, style: const TextStyle(fontSize: AppFontSize.h2, fontWeight: FontWeight.w600, color: _text)),
            ),
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']])
          Row(children: [for (final d in row) key(d, () => onKey(d))]),
        Row(children: [
          key('00', () => onKey('00')),
          key('0', () => onKey('0')),
          key('←', onBack, semantic: '지우기'),
        ]),
      ],
    );
  }
}

/// 시각 하나를 크게 보여 주는 칸(숫자판 위). [active]면 파란 테두리.
class _TimeBox extends StatelessWidget {
  final String label;
  final TimeOfDay? value;
  final String typing;
  final bool active;
  final VoidCallback? onTap;
  const _TimeBox({required this.label, required this.value, this.typing = '', this.active = true, this.onTap});

  @override
  Widget build(BuildContext context) {
    final bad = typing.isNotEmpty && value == null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: active ? AppColors.primaryLight : AppColors.bgSoft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: active ? _blue : Colors.transparent, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: AppFontSize.meta, color: AppColors.textTertiary)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                bad ? '$typing — 다시' : value == null ? '--:--' : koTime(value!),
                maxLines: 1,
                style: TextStyle(
                  fontSize: AppFontSize.h1,
                  fontWeight: FontWeight.w700,
                  color: bad ? AppColors.textTertiary : _text,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 단일 시각 선택 바텀시트(숫자판). 취소하면 null.
Future<TimeOfDay?> pickTimeSheet(
  BuildContext context, {
  TimeOfDay? initial,
  String title = '시간 선택',
  String? hint,
  bool requireInput = false,
}) {
  // requireInput: 미리 골라 두지 않는다 — 눌러야 [정하기]가 켜진다(출퇴근 대신 적기)
  final TimeOfDay? picked = requireInput ? null : initial ?? const TimeOfDay(hour: 9, minute: 0);
  var typing = '';
  return showModalBottomSheet<TimeOfDay>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: _sheetMax(context),
    builder:
        (ctx) => StatefulBuilder(
          builder: (ctx, set) {
            final value = typing.isEmpty ? picked : timeFromDigits(typing);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppSheetHandle(),
                AppSheetHeader(title),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: _TimeBox(label: hint ?? '숫자로 눌러요 · 1530 → 15:30', value: value, typing: typing),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: AppNumberPad(
                    onKey: (d) => set(() => typing = (typing + d).length > 4 ? typing : typing + d),
                    onBack: () => set(() => typing = typing.isEmpty ? '' : typing.substring(0, typing.length - 1)),
                  ),
                ),
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: 34),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                    child: AppPrimaryButton(
                      height: 48,
                      label: value == null ? '0~23시, 0~59분으로 눌러 주세요' : '${koTime(value)}로 정하기',
                      onPressed: value == null ? null : () => Navigator.pop(ctx, value),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
  );
}

/// 근무 시간(시작~종료) 시트 — 공고 작성·수정·아리 공용. 숫자판 하나로 출근·퇴근을 차례로 넣는다. 닫으면 null.
/// 종료가 시작보다 이르거나 같으면 익일로 읽는다. 시작과 종료가 같으면 알리고 닫지 않는다.
Future<(TimeOfDay, TimeOfDay)?> pickTimeRangeSheet(
  BuildContext context, {
  required TimeOfDay start,
  required TimeOfDay end,
}) {
  int toMin(TimeOfDay t) => t.hour * 60 + t.minute;
  String dur(TimeOfDay s, TimeOfDay e) {
    var d = toMin(e) - toMin(s);
    if (d <= 0) d += 1440;
    final h = d ~/ 60, m = d % 60;
    return h == 0 ? '$m분' : m == 0 ? '$h시간' : '$h시간 $m분';
  }

  var s = start, e = end;
  var editEnd = false;
  var typing = '';
  return showModalBottomSheet<(TimeOfDay, TimeOfDay)>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: _sheetMax(context),
    builder:
        (ctx) => StatefulBuilder(
          builder: (ctx, set) {
            final typed = typing.isEmpty ? null : timeFromDigits(typing);
            final ss = !editEnd && typing.isNotEmpty ? typed : s;
            final ee = editEnd && typing.isNotEmpty ? typed : e;
            void commit() {
              if (typed == null) return;
              if (editEnd) {
                e = typed;
              } else {
                s = typed;
              }
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppSheetHandle(),
                const AppSheetHeader('근무 시간'),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: _TimeBox(
                          label: '출근',
                          value: ss,
                          typing: editEnd ? '' : typing,
                          active: !editEnd,
                          onTap: () => set(() {
                            commit();
                            editEnd = false;
                            typing = '';
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _TimeBox(
                          label: '퇴근',
                          value: ee,
                          typing: editEnd ? typing : '',
                          active: editEnd,
                          onTap: () => set(() {
                            commit();
                            editEnd = true;
                            typing = '';
                          }),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Text(
                    ss == null || ee == null
                        ? '0~23시, 0~59분으로 눌러 주세요 · 1530 → 15:30'
                        : '총 ${dur(ss, ee)}${toMin(ee) <= toMin(ss) ? ' · 퇴근은 다음 날' : ''}',
                    style: const TextStyle(fontSize: AppFontSize.body2, color: AppColors.textTertiary),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: AppNumberPad(
                    onKey: (d) => set(() {
                      if ((typing + d).length > 4) return;
                      typing += d;
                      // 출근 네 자리를 다 누르면 퇴근으로 넘어간다
                      if (!editEnd && typing.length == 4 && timeFromDigits(typing) != null) {
                        s = timeFromDigits(typing)!;
                        editEnd = true;
                        typing = '';
                      }
                    }),
                    onBack: () => set(() => typing = typing.isEmpty ? '' : typing.substring(0, typing.length - 1)),
                  ),
                ),
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: 34),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                    child: AppPrimaryButton(
                      height: 48,
                      label: '확인',
                      onPressed: ss == null || ee == null
                          ? null
                          : () {
                              if (toMin(ss) == toMin(ee)) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  const SnackBar(content: Text('시작 시간과 종료 시간이 같아요.')),
                                );
                                return;
                              }
                              Navigator.pop(ctx, (ss, ee));
                            },
                    ),
                  ),
                ),
              ],
            );
          },
        ),
  );
}

/// 날짜를 숫자로(생년월일·취득일 등 먼 날짜). 19980312 → 1998년 3월 12일. 굴림 바퀴 대신(12-07 v7). 닫으면 null.
Future<DateTime?> pickYmdPadSheet(
  BuildContext context, {
  required String title,
  DateTime? initial,
  required DateTime min,
  required DateTime max,
}) {
  var typing = '';
  String shown(String b) {
    if (b.isEmpty) {
      return initial == null ? '연도·월·일 8자리' : '${initial.year}년 ${initial.month}월 ${initial.day}일';
    }
    final y = b.substring(0, b.length.clamp(0, 4));
    final m = b.length > 4 ? b.substring(4, b.length.clamp(4, 6)) : '';
    final d = b.length > 6 ? b.substring(6) : '';
    return [
      '$y${y.length == 4 ? '년' : ''}',
      if (m.isNotEmpty) '${m.length == 2 ? int.parse(m) : m}${m.length == 2 ? '월' : ''}',
      if (d.isNotEmpty) '${d.length == 2 ? int.parse(d) : d}${d.length == 2 ? '일' : ''}',
    ].join(' ');
  }

  DateTime? parse(String b) {
    if (b.isEmpty) return initial;
    if (b.length != 8) return null;
    final y = int.parse(b.substring(0, 4)), m = int.parse(b.substring(4, 6)), d = int.parse(b.substring(6));
    final date = DateTime(y, m, d);
    if (date.month != m || date.day != d || date.isBefore(min) || date.isAfter(max)) return null;
    return date;
  }

  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: _sheetMax(context),
    builder:
        (ctx) => StatefulBuilder(
          builder: (ctx, set) {
            final value = parse(typing);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppSheetHandle(),
                AppSheetHeader(title),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _blue, width: 1.5),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('숫자로 눌러요 · 19980312', style: TextStyle(fontSize: AppFontSize.meta, color: AppColors.textTertiary)),
                        const SizedBox(height: 2),
                        Text(
                          shown(typing),
                          style: TextStyle(
                            fontSize: AppFontSize.h1,
                            fontWeight: FontWeight.w700,
                            color: typing.isEmpty && initial == null ? AppColors.textTertiary : _text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: AppNumberPad(
                    onKey: (k) => set(() => typing = (typing + k).length > 8 ? typing : typing + k),
                    onBack: () => set(() => typing = typing.isEmpty ? '' : typing.substring(0, typing.length - 1)),
                  ),
                ),
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: 34),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                    child: AppPrimaryButton(
                      height: 48,
                      label: value == null
                          ? (typing.length == 8 ? '없는 날짜예요' : '8자리를 눌러 주세요')
                          : '${value.year}년 ${value.month}월 ${value.day}일로 정하기',
                      onPressed: value == null ? null : () => Navigator.pop(ctx, value),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
  );
}

/// 공고 작성 전용 근무 시간 시트(#2387) — 24시간제 숫자를 직접 적거나 자주 쓰는 시각을 누른다. 닫으면 null.
/// 비어 있던 칸은 '선택'으로 두고 대신 정하지 않는다. 퇴근이 다음 날이면 한 번 확인해야 적용된다.
Future<(TimeOfDay, TimeOfDay)?> pickPostTimeSheet(
  BuildContext context, {
  TimeOfDay? start,
  TimeOfDay? end,
  bool editEnd = false,
}) => showModalBottomSheet<(TimeOfDay, TimeOfDay)>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _PostTimeSheet(start: start, end: end, editEnd: editEnd),
);

class _PostTimeSheet extends StatefulWidget {
  final TimeOfDay? start, end;
  final bool editEnd;
  const _PostTimeSheet({this.start, this.end, required this.editEnd});
  @override
  State<_PostTimeSheet> createState() => _PostTimeSheetState();
}

class _PostTimeSheetState extends State<_PostTimeSheet> {
  late TimeOfDay? _s = widget.start, _e = widget.end;
  late bool _end = widget.editEnd;
  // 이미 정해 둔 야간 근무를 다시 열면 확인한 것으로 본다. 시각을 바꾸면 다시 묻는다
  late bool _nightOk = _s != null && _e != null;
  final _ctrl = TextEditingController();

  static int _min(TimeOfDay t) => t.hour * 60 + t.minute;
  static TimeOfDay _at(int h) => TimeOfDay(hour: h, minute: 0);
  bool get _same => _s != null && _s == _e;
  bool get _night => _s != null && _e != null && _min(_e!) < _min(_s!);
  bool get _bad => _ctrl.text.isNotEmpty && timeFromDigits(_ctrl.text) == null;
  bool get _valid => !_bad && _s != null && _e != null && !_same && (!_night || _nightOk);

  String get _total {
    final d = (_min(_e!) - _min(_s!) + 1440) % 1440;
    return [if (d >= 60) '${d ~/ 60}시간', if (d % 60 > 0) '${d % 60}분'].join(' ');
  }

  void _set(TimeOfDay? t) {
    if (_end) {
      _e = t;
    } else {
      _s = t;
    }
    _nightOk = false;
  }

  void _focus(bool end) => setState(() {
    _end = end;
    _ctrl.clear();
  });

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final side = _end ? '퇴근' : '출근';
    final quick = _end ? const [13, 17, 18, 19, 22, 6] : const [9, 10, 11, 13, 18, 22];
    final cur = _end ? _e : _s;
    final msg = _bad
        ? '$side 시각을 확인해 주세요. 예) 9, 930, 1830'
        : _s == null
        ? '출근 시각을 골라 주세요.'
        : _e == null
        ? '퇴근 시각을 골라 주세요.'
        : _same
        ? '출근과 퇴근이 같아요. 시간을 확인해 주세요.'
        : _night && !_nightOk
        ? '다음 날 ${koTime(_e!)} 퇴근 · 총 $_total 근무가 맞는지 확인해 주세요.'
        : '${koTime(_s!)} – ${_night ? '다음 날 ' : ''}${koTime(_e!)} · 총 $_total';
    Widget box(bool end) {
      final v = end ? _e : _s, on = end == _end;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            onTap: () => _focus(end),
            child: Container(
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: on ? AppColors.primaryLight : AppColors.bgCard,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: on ? AppColors.primaryDark : AppColors.border, width: 1.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(end ? '퇴근' : '출근', style: AppTextStyles.body2),
                  FittedBox(
                    child: Text(
                      v == null ? '선택' : koTime(v),
                      style: AppTextStyles.h2.copyWith(color: v == null ? AppColors.textSecondary : _text),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return AppSheetFrame(
      title: '근무 시간',
      closeTooltip: '닫기',
      onClose: () => Navigator.pop(context),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [box(false), const SizedBox(width: 8), box(true)]),
          const SizedBox(height: 16),
          Text('$side 시각 · 24시간제', style: AppTextStyles.body2.copyWith(color: _text, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(
            controller: _ctrl,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
            style: AppTextStyles.h3,
            decoration: InputDecoration(
              hintText: '예) 9, 930, 1830',
              filled: false,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              border: _line(AppColors.border),
              enabledBorder: _line(AppColors.border),
              focusedBorder: _line(AppColors.primaryDark),
            ),
            onChanged: (v) => setState(() {
              _set(timeFromDigits(v));
              // 출근 네 자리를 다 적으면 비어 있는 퇴근으로 넘어간다
              if (!_end && _e == null && v.length == 4 && _s != null) {
                _end = true;
                _ctrl.clear();
              }
            }),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final h in quick)
                PostChip(
                  label: koTime(_at(h)),
                  selected: cur == _at(h),
                  onTap: () => setState(() {
                    _set(_at(h));
                    _ctrl.clear();
                    if (!_end && _e == null) _end = true;
                  }),
                ),
            ],
          ),
        ],
      ),
      // 안내와 다음 날 확인은 늘 보이는 아래 칸에 — 작은 화면·키보드에서 가려지면 왜 안 눌리는지 모른다
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              keepWords(msg),
              style: AppTextStyles.body1.copyWith(
                fontWeight: FontWeight.w600,
                color: _bad || _same ? AppColors.error : _text,
              ),
            ),
          ),
          if (_night && !_bad)
            PostCheck(
              label: '다음 날 ${koTime(_e!)} 퇴근 확인',
              value: _nightOk,
              onChanged: (v) => setState(() => _nightOk = v),
            ),
          const SizedBox(height: 10),
          AppPrimaryButton(
            label: '근무 시간 적용',
            onPressed: _valid ? () => Navigator.pop(context, (_s!, _e!)) : null,
          ),
        ],
      ),
    );
  }

  static OutlineInputBorder _line(Color c) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(AppRadius.md),
    borderSide: BorderSide(color: c, width: 1.5),
  );
}

/// 고르는 칸 — 고르면 체크와 파란 테두리(색만으로 알리지 않는다). 공고 작성 화면과 시간 시트가 같이 쓴다.
class PostChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  const PostChip({super.key, required this.label, required this.selected, required this.onTap, this.icon});

  @override
  Widget build(BuildContext context) {
    final mark = selected ? Icons.check_rounded : icon;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.primaryLight : AppColors.bgCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: selected ? AppColors.primaryDark : AppColors.border, width: 1.5),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (mark != null) ...[
                    Icon(mark, size: 18, color: selected ? AppColors.primaryDark : AppColors.textSecondary),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: AppTextStyles.body1.copyWith(
                        fontWeight: FontWeight.w600,
                        color: selected ? AppColors.primaryDark : AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 체크 한 줄(높이 48) — 시간 협의·일한 날에 지급·다음 날 퇴근 확인
class PostCheck extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  const PostCheck({super.key, required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    checked: value,
    child: InkWell(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      onTap: () => onChanged(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              value ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              size: 22,
              color: value ? AppColors.primaryDark : AppColors.textTertiary,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(label, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    ),
  );
}
