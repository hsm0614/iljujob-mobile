import 'package:flutter/material.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/utils/home_job_search.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/job_list_tile.dart';

/// 검색 시트를 닫으며 홈에 돌려주는 것. [job]이면 조건을 건 뒤 그 공고를 열고, [pickDay]면 근무일 시트,
/// [ai]면 그 글로 문장 검색을 연다
typedef HomeSearchResult = ({HomeFilter filter, Job? job, bool pickDay, String? ai});

/// 조건 하나(✕로 해제)
class HomeFilterTag extends StatelessWidget {
  final String label;
  final VoidCallback onRemove;
  const HomeFilterTag(this.label, {super.key, required this.onRemove});

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$label 해제',
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onRemove,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6), // 보이는 크기보다 넓게 눌린다
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 7, 6),
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.btnSm.copyWith(color: AppColors.primaryDark),
                ),
              ),
              const SizedBox(width: 3),
              const Icon(Icons.close_rounded, size: 14, color: AppColors.primaryDark),
            ],
          ),
        ),
      ),
    ),
  );
}

/// '당일지급 해제 … 1개 보기' 줄들. 홈 빈 화면·필터·검색 시트가 같이 쓴다
class HomeWaysOut extends StatelessWidget {
  final List<WayOut> ways;
  final ValueChanged<HomeFilter> onPick;
  const HomeWaysOut(this.ways, {super.key, required this.onPick});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        ways.first.parts > 1
            ? '조건 ${ways.first.parts}개를 함께 바꾸면 공고가 나와요.'
            : '다른 조건은 그대로 두고 하나만 바꿔보세요.',
        textAlign: TextAlign.center,
        style: AppTextStyles.body2,
      ),
      const SizedBox(height: 10),
      for (final w in ways)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: AppColors.bgCard,
            shape: RoundedRectangleBorder(
              side: const BorderSide(color: AppColors.border),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onPick(w.filter),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(w.label, style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary)),
                      ),
                      const SizedBox(width: 8),
                      Text('${w.count}개 보기', style: AppTextStyles.btnMd.copyWith(color: AppColors.primaryDark)),
                      const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.primaryDark),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class HomeSearchSheet extends StatefulWidget {
  final HomeFilter filter;

  /// 지금 범위에서 받은 공고 전부(조건 걸기 전)
  final List<Job> jobs;

  /// 홈 목록과 같은 거르기·정렬
  final List<Job> Function(HomeFilter) resultsOf;
  final String? Function(Job) kmOf;
  final String? Function(Job) imageOf;
  final DateTime? now;

  const HomeSearchSheet({
    super.key,
    required this.filter,
    required this.jobs,
    required this.resultsOf,
    required this.kmOf,
    required this.imageOf,
    this.now,
  });

  @override
  State<HomeSearchSheet> createState() => _HomeSearchSheetState();
}

class _HomeSearchSheetState extends State<HomeSearchSheet> {
  static const _previewMax = 20;
  late HomeFilter _f = widget.filter;
  late final _ctrl = TextEditingController(text: widget.filter.query);
  late final DateTime _now = widget.now ?? DateTime.now();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _close(HomeFilter f, {Job? job, bool pickDay = false, String? ai}) =>
      Navigator.pop<HomeSearchResult>(context, (filter: f, job: job, pickDay: pickDay, ai: ai));

  void _type(String q) {
    _ctrl.value = TextEditingValue(text: q, selection: TextSelection.collapsed(offset: q.length));
    setState(() => _f = _f.copyWith(query: q.trim()));
  }

  Widget _title(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
    child: Text(t, style: AppTextStyles.h3),
  );

  Widget _row(String title, VoidCallback onTap, {int? count}) => AppSheetTile(
    title: title,
    onTap: onTap,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (count != null) Text('$count개', style: AppTextStyles.body2),
        const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.textTertiary),
      ],
    ),
  );

  Widget _preview(Job j) {
    final image = widget.imageOf(j);
    final icon = JobCategoryIcon(category: j.category, size: 48);
    return InkWell(
      onTap: () => _close(_f, job: j),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Row(
          children: [
            if (image == null)
              icon
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: Image.network(
                  image, width: 48, height: 48, cacheWidth: 144, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => icon,
                ),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(j.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    [
                      jobScheduleText(j, _now),
                      if (widget.kmOf(j) case final km?) km,
                      if ((j.company ?? '').trim().isNotEmpty) j.company!.trim(),
                    ].join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.body2,
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.textTertiary),
          ],
        ),
      ),
    );
  }

  /// 날짜 말이 있으면 결과 대신 '어느 근무일인지'를 먼저 묻는다 — 하루와 매주를 마음대로 정하지 않는다
  List<Widget> _dayQuestion(DayPhrase p) {
    final options = [
      for (final d in p.options)
        if (_f.copyWith(query: p.rest, day: d) case final f when f.count(widget.jobs) > 0) f,
    ];
    final tail = p.rest.isEmpty ? '' : ' · ${p.rest}';
    final literal = _f.count(widget.jobs); // 공고 글에 '주말' 같은 말이 그대로 적힌 경우
    return [
      _title(options.isEmpty ? '이 날짜에 맞는 공고를 찾지 못했어요' : '${p.word} 근무일을 선택해 주세요'),
      for (final f in options)
        _row('${f.day.label}$tail', () => _close(f), count: f.count(widget.jobs)),
      if (options.isEmpty) ...[
        _row('근무일 고르기', () => _close(_f.copyWith(query: p.rest), pickDay: true)),
        if (_f.copyWith(query: p.rest) case final f when f.count(widget.jobs) > 0)
          _row(p.rest.isEmpty ? '날짜 없이 보기' : '날짜 빼고 ‘${p.rest}’ 보기', () => _close(f), count: f.count(widget.jobs)),
      ] else if (_f.day != DayFilter.any)
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Text('기존 근무일을 선택한 일정으로 바꿔요.', style: AppTextStyles.body2),
        ),
      if (literal > 0) _row('‘${_f.query}’ 글자 그대로 찾기', () => _close(_f), count: literal),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final keyboard = mq.viewInsets.bottom;
    final phrase = parseDayPhrase(_f.query, _now);
    final results = phrase == null ? widget.resultsOf(_f) : const <Job>[];
    final ways = phrase == null && results.isEmpty ? waysOut(widget.jobs, _f) : const <WayOut>[];
    final tags = _f.parts.where((p) => p != FilterPart.query);
    final room = mq.size.height - keyboard - mq.padding.top;
    final canGo = phrase == null && results.isNotEmpty;
    final tight = room <= 420; // 작은 폰에서 키보드가 올라온 때 — 제목·취소를 접고 결과부터
    // 일반 검색으로 안 잡히는 건 문장으로 — 같은 검색 안에서 AI로 넘어간다
    final aiLink = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: AppTextLink(
          "'주말 성수 카페'처럼 문장으로 찾아보기",
          icon: Icons.auto_awesome_outlined,
          onPressed: () => _close(widget.filter, ai: _f.query),
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SizedBox(
        height: room < mq.size.height * 0.85 ? room : mq.size.height * 0.85,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppSheetHandle(),
            if (!tight) const AppSheetHeader('공고 검색'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
              child: TextField(
                controller: _ctrl,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: (v) => setState(() => _f = _f.copyWith(query: v.trim())),
                onEditingComplete: () {}, // 결과가 없으면 키보드를 내리지 않는다
                onSubmitted: (_) {
                  if (canGo) _close(_f);
                },
                style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary),
                decoration: InputDecoration(
                  hintText: '지역, 업종, 업체명 검색',
                  prefixIcon: const Icon(Icons.search_rounded, color: AppColors.textSecondary),
                  suffixIcon: _ctrl.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '입력 지우기',
                          onPressed: () => _type(''),
                          icon: const Icon(Icons.close_rounded, size: 20, color: AppColors.textSecondary),
                        ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 12),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  if (tags.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Wrap(
                        spacing: 6,
                        children: [
                          for (final p in tags)
                            HomeFilterTag(_f.partLabel(p), onRemove: () => setState(() => _f = _f.without([p]))),
                        ],
                      ),
                    ),
                  if (!tight) aiLink,
                  if (phrase != null)
                    ..._dayQuestion(phrase)
                  else if (_f.query.isEmpty) ...[
                    _title('이렇게 찾아보세요'),
                    for (final s in const ['서빙', '토요일 카페', '하루만']) _row(s, () => _type(s)),
                  ] else ...[
                    _title('검색 결과 ${results.length}개'),
                    for (final j in results.take(_previewMax)) _preview(j),
                    if (ways.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                        child: HomeWaysOut(ways, onPick: _close),
                      )
                    else if (results.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20),
                        child: Text('검색어를 바꾸거나 보는 범위를 넓혀보세요.', style: AppTextStyles.body2),
                      ),
                  ],
                  if (tight) aiLink,
                ],
              ),
            ),
            if (canGo || !tight) ...[
            const Divider(height: 1, color: AppColors.borderSub),
            Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, keyboard > 0 ? 8 : 12 + mq.padding.bottom),
              child: canGo
                  ? AppPrimaryButton(height: 48, label: '공고 ${results.length}개 보기', onPressed: () => _close(_f))
                  : AppGrayButton(height: 48, label: '취소', onPressed: () => Navigator.pop(context)),
            ),
            ],
          ],
        ),
      ),
    );
  }
}
