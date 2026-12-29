// 공고 작성 화면 부품(#2387): 날짜 계산, 하는 일 찾기, 두 주 달력.
import 'package:flutter/material.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/config/job_categories.dart';
import 'package:iljujob/utils/date_ymd.dart';
import 'package:iljujob/widget/app_motion.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/picker_sheets.dart';

const kWeekdays = ['월', '화', '수', '목', '금', '토', '일'];

DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime plusDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// '1/2(토)'
String shortDay(DateTime d) => '${d.month}/${d.day}(${kWeekdays[d.weekday - 1]})';
String shortDays(List<DateTime> days) => days.map(shortDay).join(' · ');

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

/// 처음 화면에 바로 보이는 일 — 그림 색은 구분용
const kQuickJobs = <(String, IconData, Color)>[
  ('행사스태프', Icons.celebration_outlined, AppColors.primaryDark),
  ('홀서빙', Icons.restaurant_outlined, AppColors.warningText),
  ('시식·홍보', Icons.campaign_outlined, AppColors.badgeSameDay),
  ('매장판매', Icons.shopping_bag_outlined, AppColors.badgeSafe),
  ('카페·바리스타', Icons.local_cafe_outlined, AppColors.badgeNew),
  ('포장', Icons.inventory_2_outlined, AppColors.textBody),
];

const _synonyms = {
  '계산원': '캐셔 계산대 캐시어',
  '홀서빙': '서빙 홀 알바 식당 웨이터',
  '카페·바리스타': '커피 바리스타 카페',
  '행사스태프': '행사 알바 행사스탭 행사스텝 팝업 스탭 스텝',
  '시식·홍보': '판촉 시식 홍보 시식알바',
  '매장판매': '판매원 옷가게',
  '안내·접수': '데스크 인포 안내원',
  '주방보조': '주방 식당 조리보조',
};

String _plain(String s) => s.replaceAll(RegExp(r'[\s·]'), '').toLowerCase();

/// 업종·업무 이름과 흔히 쓰는 다른 이름으로 찾는다. 빈 말이면 전부.
List<(String, List<String>)> findJobs(String query) {
  final q = _plain(query);
  return [
    for (final c in jobCategories)
      if ([
        for (final s in c.sub)
          if (q.isEmpty || _plain('${c.name} $s ${_synonyms[s] ?? ''}').contains(q)) s,
      ] case final hit when hit.isNotEmpty)
        (c.name, hit),
  ];
}

/// 하는 일 하나 고르기. 닫으면 null
Future<String?> pickJobSheet(BuildContext context) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => const _JobSheet(),
);

class _JobSheet extends StatefulWidget {
  const _JobSheet();
  @override
  State<_JobSheet> createState() => _JobSheetState();
}

class _JobSheetState extends State<_JobSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final found = findJobs(_query);
    return AppSheetFrame(
      title: '하는 일 찾기',
      closeTooltip: '닫기',
      onClose: () => Navigator.pop(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            onChanged: (v) => setState(() => _query = v),
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: '업종이나 업무 검색',
              prefixIcon: Icon(Icons.search_rounded, color: AppColors.textSecondary),
            ),
          ),
          if (found.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Text('일치하는 일이 없어요. 다른 단어로 찾아보세요.', textAlign: TextAlign.center, style: AppTextStyles.body1),
            ),
          for (final (major, jobs) in found) ...[
            const SizedBox(height: 18),
            Text(major, style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final j in jobs) PostChip(label: j, selected: false, onTap: () => Navigator.pop(context, j))],
            ),
          ],
        ],
      ),
    );
  }
}

/// 같은 업종에서 함께 맡길 일 여러 개. 닫으면 null
Future<List<String>?> pickMoreJobsSheet(BuildContext context, String major, List<String> picked) {
  final now = [...picked];
  final subs = {for (final c in jobCategories) if (c.name == major) ...c.sub, ...picked};
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AppSheetFrame(
        title: '함께 맡길 일 선택',
        subtitle: major.isEmpty ? '함께 맡길 일을 고르세요.' : '$major에서 함께 맡길 일을 고르세요.',
        body: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final j in subs)
              PostChip(label: j, selected: now.contains(j), onTap: () => set(() => now.contains(j) ? now.remove(j) : now.add(j))),
          ],
        ),
        bottom: AppPrimaryButton(label: '선택 완료', onPressed: now.isEmpty ? null : () => Navigator.pop(ctx, now)),
      ),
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

/// 두 주 달력 — 누른 날만 파랗다. 사이에 낀 날은 칠하지 않는다. 다시 누르면 빠진다.
class TwoWeekCalendar extends StatefulWidget {
  final DateTime today;
  final List<DateTime> selected;
  final ValueChanged<DateTime> onTap;
  const TwoWeekCalendar({super.key, required this.today, required this.selected, required this.onTap});
  @override
  State<TwoWeekCalendar> createState() => _TwoWeekCalendarState();
}

class _TwoWeekCalendarState extends State<TwoWeekCalendar> {
  late final DateTime _monday = plusDays(widget.today, 1 - widget.today.weekday);
  static const _lastPage = 25; // 1년
  late int _page = widget.selected.isEmpty
      ? 0
      : (widget.selected.first.difference(_monday).inDays ~/ 14).clamp(0, _lastPage);

  void _move(int n) => setState(() => _page = (_page + n).clamp(0, _lastPage));

  @override
  Widget build(BuildContext context) {
    final days = [for (var i = 0; i < 14; i++) plusDays(_monday, _page * 14 + i)];
    final a = days.first, b = days.last;
    final title = a.year != b.year
        ? '${a.year}년 ${a.month}월 – ${b.year}년 ${b.month}월'
        : a.month != b.month
        ? '${a.year}년 ${a.month}월 – ${b.month}월'
        : '${a.year}년 ${a.month}월';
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
                tooltip: '앞 두 주',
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
                tooltip: '다음 두 주',
                onPressed: _page < _lastPage ? () => _move(1) : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Row(
            children: [
              for (final w in kWeekdays)
                Expanded(child: Text(w, textAlign: TextAlign.center, style: AppTextStyles.body2.copyWith(fontSize: AppFontSize.meta))),
            ],
          ),
          const SizedBox(height: 4),
          for (var r = 0; r < 2; r++) Row(children: [for (final d in days.skip(r * 7).take(7)) Expanded(child: _day(d))]),
        ],
      ),
    );
  }

  Widget _day(DateTime d) {
    final off = d.isBefore(widget.today);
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
                d.day == 1 ? '${d.month}/1' : '${d.day}',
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
