part of 'work_tab.dart';

const recordExportNotice =
    '임금명세서가 아니에요. 실제 지급액·지급일·주휴·가산수당·공제는 반영되지 않았어요. 확인 전·계산 안 된 건이 섞여 있을 수 있어요.';

Future<void> showRecordExport(BuildContext context, AriBoardService service, {int? site, String? siteName}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => RecordExportSheet(service: service, site: site, siteName: siteName),
    );

String _ko(DateTime d) => '${d.month}월 ${d.day}일';

class RecordExportSheet extends StatefulWidget {
  final AriBoardService service;
  /// 고른 현장만 받을 때. null이면 모든 현장
  final int? site;
  final String? siteName;
  const RecordExportSheet({super.key, required this.service, this.site, this.siteName});
  @override
  State<RecordExportSheet> createState() => _RecordExportSheetState();
}

class _RecordExportSheetState extends State<RecordExportSheet> {
  DateTime from = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime to = DateTime(DateTime.now().year, DateTime.now().month + 1, 0);
  String period = '이번 달';
  String by = 'person';
  bool busy = false;
  String? error;

  void selectPeriod(String value) => setState(() {
    period = value;
    final now = DateTime.now();
    if (value == '지난달') {
      from = DateTime(now.year, now.month - 1);
      to = DateTime(now.year, now.month, 0);
    } else if (value == '이번 달') {
      from = DateTime(now.year, now.month);
      to = DateTime(now.year, now.month + 1, 0);
    }
  });

  Future<void> choose(bool start) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: start ? from : to,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (selected != null && mounted)
      setState(() {
        period = '직접';
        if (start) {
          from = selected;
          if (to.isBefore(from)) to = selected;
        } else {
          to = selected;
          if (from.isAfter(to)) from = selected;
        }
      });
  }

  Future<void> send() async {
    if (to.difference(from).inDays > 61) {
      setState(() => error = '기간은 최대 62일까지 골라 주세요.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    final start = DateFormat('yyyy-MM-dd').format(from);
    final end = DateFormat('yyyy-MM-dd').format(to);
    try {
      final bytes = await widget.service.exportRecords(start, end, by, widget.site);
      final file = File(
        '${Directory.systemTemp.path}/albailju-records-${start}_$end.csv',
      );
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/csv')],
          text: recordExportNotice,
        ),
      );
    } catch (e) {
      if (mounted && await handleWorkTabPaid(context, e)) return;
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppSheetFrame(
    title: '출퇴근·기본급 참고 기록',
    subtitle: recordExportNotice,
    bottom: AppPrimaryButton(
      label: '기록 받기',
      onPressed: busy ? null : send,
      loading: busy,
    ),
    body: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.site != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(keepWords('${widget.siteName ?? '고른 현장'} 기록만 받아요.'), style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary)),
          ),
        Text('기간', style: AppTextStyles.body2),
        const SizedBox(height: 6),
        AppSegment<String>(
          items: const [('지난달', '지난달'), ('이번 달', '이번 달'), ('직접', '직접')],
          value: period,
          onChanged: selectPeriod,
        ),
        if (period == '직접')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                AppHeadPill(
                  _ko(from),
                  filled: false,
                  onPressed: () => choose(true),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text('~'),
                ),
                AppHeadPill(
                  _ko(to),
                  filled: false,
                  onPressed: () => choose(false),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        if (widget.site == null) ...[
          Text('묶음', style: AppTextStyles.body2),
          const SizedBox(height: 6),
          AppSegment<String>(
            items: const [('person', '사람별'), ('site', '현장별')],
            value: by,
            onChanged: (v) => setState(() => by = v),
          ),
        ],
        if (error != null)
          Text(
            error!,
            style: AppTextStyles.body2.copyWith(color: AppColors.error),
          ),
      ],
    ),
  );
}
