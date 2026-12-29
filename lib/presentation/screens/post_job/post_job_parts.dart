// 공고 작성 화면 부품: 날짜·공휴일 계산, 업종 칸, 월별 달력.
import 'package:flutter/material.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/utils/date_ymd.dart';
import 'package:iljujob/widget/app_motion.dart';
import 'package:iljujob/widget/app_ui.dart';

const kWeekdays = ['월', '화', '수', '목', '금', '토', '일'];

DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime plusDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// '1/2(토)'
String shortDay(DateTime d) => '${d.month}/${d.day}(${kWeekdays[d.weekday - 1]})';
String shortDays(List<DateTime> days) => days.map(shortDay).join(', ');

/// [start]부터 [weeks]주 안에서 고른 요일에 해당하는 실제 날짜
List<DateTime> repeatDates(DateTime start, int weeks, Iterable<String> weekdays) => [
  for (var i = 0; i < weeks * 7; i++)
    if (weekdays.contains(kWeekdays[plusDays(start, i).weekday - 1])) plusDays(start, i),
];

/// 이어진 7일 안에 가장 많이 일하는 날 수 — 주급 최저 계산(떨어진 날을 기간으로 세지 않는다)
int busiestWeek(List<DateTime> days) {
  var most = 0;
  for (final a in days) {
    final n = days.where((d) => !d.isBefore(a) && d.isBefore(plusDays(a, 7))).length;
    if (n > most) most = n;
  }
  return most;
}

/// 관공서 공휴일과 대체공휴일 — 우주항공청 2027 월력요항(한국천문연구원 달력). 해마다 6월 말 발표되면 다음 해를 더한다
const _holidays = {
  '2027-01-01', '2027-02-06', '2027-02-07', '2027-02-08', '2027-02-09', '2027-03-01', //
  '2027-05-01', '2027-05-03', '2027-05-05', '2027-05-13', '2027-06-06', '2027-07-17', '2027-07-19', //
  '2027-08-15', '2027-08-16', '2027-09-14', '2027-09-15', '2027-09-16', '2027-10-03', '2027-10-04', //
  '2027-10-09', '2027-10-11', '2027-12-25', '2027-12-27',
};
bool isHoliday(DateTime d) => _holidays.contains(toYmd(d));

/// '월~금', 떨어져 있으면 '월·수·금'
String weekdaysText(Iterable<String> picked) {
  final at = [for (final (i, w) in kWeekdays.indexed) if (picked.contains(w)) i];
  final row = at.length > 2 && at.last - at.first == at.length - 1;
  return row ? '${kWeekdays[at.first]}~${kWeekdays[at.last]}' : at.map((i) => kWeekdays[i]).join('·');
}

/// 업종 칸 — 저장하는 이름(job_categories), 보이는 이름, 그림. '기타'는 마지막 줄 넓은 칸
const kPostMajors = <(String, String, IconData)>[
  ('이벤트·행사', '이벤트·행사', Icons.celebration_outlined),
  ('서비스·판매', '서비스·판매', Icons.shopping_bag_outlined),
  ('음식점·카페', '음식점·카페', Icons.restaurant_outlined),
  ('건설·현장', '건설·현장', Icons.engineering_outlined),
  ('사무·행정', '사무·행정', Icons.business_center_outlined),
  ('제조·공장', '제조·공장', Icons.factory_outlined),
  ('물류·배송', '물류·배송', Icons.local_shipping_outlined),
  ('청소·시설관리', '청소·시설', Icons.cleaning_services_outlined),
  ('편의점·마트', '편의점·마트', Icons.storefront_outlined),
  ('반도체·전자생산', '반도체·전자', Icons.memory_outlined),
  ('기타', '기타', Icons.grid_view_outlined),
];

/// 업종 고르기 — 세 칸씩. 좁거나 글씨가 크면 그림 없이 두 칸씩
class MajorGrid extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const MajorGrid({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final roomy = box.maxWidth / MediaQuery.textScalerOf(context).scale(1) >= 300;
      final cols = roomy ? 3 : 2;
      const gap = 8.0;
      final cell = ((box.maxWidth - gap * (cols - 1)) / cols).floorToDouble();
      Widget tile(String name, String label, IconData icon) {
        final on = value == name, last = name == '기타';
        final color = on ? AppColors.primaryDark : AppColors.textPrimary;
        final text = FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, style: AppTextStyles.body1.copyWith(fontSize: AppFontSize.button, fontWeight: on ? FontWeight.w700 : FontWeight.w600, color: color)),
        );
        final pic = Icon(icon, size: 24, color: on ? AppColors.primaryDark : AppColors.textBody);
        return SizedBox(
          width: last ? box.maxWidth - (cell + gap) * ((kPostMajors.length - 1) % cols) : cell,
          child: Semantics(
            button: true,
            selected: on,
            child: Material(
              color: on ? AppColors.primaryLight : AppColors.bgCard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
                side: BorderSide(color: on ? AppColors.primaryDark : AppColors.border, width: 1.5),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: () => onChanged(name),
                child: Container(
                  height: roomy ? 72 : 52,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: !roomy
                      ? text
                      : last
                      ? Row(mainAxisSize: MainAxisSize.min, children: [pic, const SizedBox(width: 8), Flexible(child: text)])
                      : Column(mainAxisSize: MainAxisSize.min, children: [pic, const SizedBox(height: 4), Flexible(child: text)]),
                ),
              ),
            ),
          ),
        );
      }

      return Wrap(spacing: gap, runSpacing: gap, children: [for (final (name, label, icon) in kPostMajors) tile(name, label, icon)]);
    },
  );
}

/// 굵은 제목과 설명, 오른쪽 스위치. [onChanged]가 null이면 못 누른다
class PostToggle extends StatelessWidget {
  final String title, sub;
  final bool value;
  final ValueChanged<bool>? onChanged;
  const PostToggle(this.title, this.sub, {super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(keepWords(title), style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(keepWords(sub), style: AppTextStyles.body2),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Semantics(label: title, child: Switch.adaptive(value: value, activeTrackColor: AppColors.primaryDark, onChanged: onChanged)),
      ],
    ),
  );
}

/// 나눠 고르기 — 고른 칸에 체크(색만으로 알리지 않는다). [value]가 null이면 아직 안 고름
class PostSegment<T> extends StatelessWidget {
  final List<(T, String)> items;
  final T? value;
  final ValueChanged<T> onChanged;
  const PostSegment({super.key, required this.items, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(color: AppColors.bgMuted, borderRadius: BorderRadius.circular(AppRadius.md)),
    child: Row(
      children: [
        for (final (v, label) in items)
          Expanded(
            child: Semantics(
              button: true,
              selected: v == value,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(v),
                child: AnimatedContainer(
                  duration: AppMotion.fast,
                  height: 48,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: v == value ? AppColors.bgCard : Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    boxShadow: v == value ? AppShadows.card : null,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (v == value) ...[
                          const Icon(Icons.check_rounded, size: 16, color: AppColors.primaryDark),
                          const SizedBox(width: 3),
                        ],
                        Text(
                          label,
                          style: AppTextStyles.body1.copyWith(
                            fontSize: AppFontSize.button,
                            fontWeight: v == value ? FontWeight.w700 : FontWeight.w500,
                            color: v == value ? AppColors.textPrimary : AppColors.textBody,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// 달을 넘겨도 고른 날만 파랗게 남긴다. 사이에 낀 날은 근무일이 아니다.
class PostingMonthCalendar extends StatefulWidget {
  final DateTime today;
  final List<DateTime> selected;
  final ValueChanged<DateTime> onTap;
  const PostingMonthCalendar({super.key, required this.today, required this.selected, required this.onTap});
  @override
  State<PostingMonthCalendar> createState() => _PostingMonthCalendarState();
}

class _PostingMonthCalendarState extends State<PostingMonthCalendar> {
  int _monthOf(DateTime day) => (day.year - widget.today.year) * 12 + day.month - widget.today.month;
  // 이번 주 월요일부터 52주라는 기존 등록 범위를 유지한다.
  late final DateTime _last = plusDays(widget.today, 364 - widget.today.weekday);
  late int _page = widget.selected.isEmpty ? 0 : _monthOf(widget.selected.first).clamp(0, _monthOf(_last));

  void _move(int n) => setState(() => _page = (_page + n).clamp(0, _monthOf(_last)));

  @override
  Widget build(BuildContext context) {
    final month = DateTime(widget.today.year, widget.today.month + _page);
    final offset = month.weekday % 7;
    final count = DateUtils.getDaysInMonth(month.year, month.month);
    final title = '${month.year}년 ${month.month}월';
    return GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() > 200) _move(v < 0 ? 1 : -1);
      },
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '이전 달',
                onPressed: _page > 0 ? () => _move(-1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(title, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
                ),
              ),
              IconButton(
                tooltip: '다음 달',
                onPressed: _page < _monthOf(_last) ? () => _move(1) : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Row(
            children: [
              for (final w in '일월화수목금토'.split(''))
                Expanded(child: Text(w, textAlign: TextAlign.center, style: AppTextStyles.body2.copyWith(
                  fontSize: AppFontSize.meta, color: w == '일' ? AppColors.error : w == '토' ? AppColors.primaryDark : AppColors.textBody))),
            ],
          ),
          const SizedBox(height: 4),
          for (var row = 0; row < count + offset; row += 7)
            Row(children: [
              for (var i = row; i < row + 7; i++)
                Expanded(child: i < offset || i >= offset + count ? const SizedBox.shrink() : _day(plusDays(month, i - offset))),
            ]),
        ],
      ),
    );
  }

  Widget _day(DateTime d) {
    final off = d.isBefore(widget.today) || d.isAfter(_last);
    final on = !off && widget.selected.contains(d);
    return Semantics(
      button: !off,
      enabled: !off,
      selected: on,
      excludeSemantics: true,
      label: '${d.month}월 ${d.day}일 ${kWeekdays[d.weekday - 1]}요일',
      onTap: off ? null : () => widget.onTap(d),
      child: GestureDetector(
        key: ValueKey('day-${toYmd(d)}'),
        behavior: HitTestBehavior.opaque,
        onTap: off ? null : () => widget.onTap(d),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: AnimatedContainer(
            duration: AppMotion.fast,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? AppColors.primaryDark : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${d.day}',
                style: AppTextStyles.body1.copyWith(
                  fontWeight: on ? FontWeight.w700 : FontWeight.w400,
                  color: on ? Colors.white : off ? AppColors.textDisabled : AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 누르면 고르거나 고치는 한 줄 — 그림, 굵은 제목, 설명 여러 줄, ›
class PostRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<String> lines;
  final VoidCallback? onTap;
  final bool divider;
  final Widget? trailing;
  final int maxLines;
  const PostRow({
    super.key,
    required this.icon,
    required this.title,
    this.lines = const [],
    required this.onTap,
    this.divider = false,
    this.trailing,
    this.maxLines = 3,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: divider ? const BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))) : null,
        child: Row(
          children: [
            Icon(icon, size: 22, color: AppColors.textSecondary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(keepWords(title), style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
                  for (final l in lines)
                    if (l.isNotEmpty) Text(keepWords(l), maxLines: maxLines, overflow: TextOverflow.ellipsis, style: AppTextStyles.body2),
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing ?? const Icon(Icons.chevron_right_rounded, size: 22, color: AppColors.textTertiary),
          ],
        ),
      ),
    ),
  );
}
