part of 'work_tab.dart';

const recordExportNotice =
    '임금명세서가 아니에요. 실제 지급액·지급일·주휴·가산수당·공제는 반영되지 않았어요. 확인 전·계산 안 된 건이 섞여 있을 수 있어요.';

Future<void> showRecordExport(BuildContext context, AriBoardService service) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => RecordExportSheet(service: service),
    );

class RecordExportSheet extends StatefulWidget {
  final AriBoardService service;
  const RecordExportSheet({super.key, required this.service});
  @override
  State<RecordExportSheet> createState() => _RecordExportSheetState();
}

class _RecordExportSheetState extends State<RecordExportSheet> {
  DateTime from = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime to = DateTime(DateTime.now().year, DateTime.now().month + 1, 0);
  String period = '이번 달', by = 'person';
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
      final bytes = await widget.service.exportRecords(start, end, by);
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
        Text('기간', style: AppTextStyles.body2),
        Wrap(
          spacing: 8,
          children: [
            for (final p in ['지난달', '이번 달', '직접'])
              ChoiceChip(
                label: Text(p),
                selected: period == p,
                onSelected: (_) => selectPeriod(p),
              ),
          ],
        ),
        if (period == '직접')
          Row(
            children: [
              TextButton(
                onPressed: () => choose(true),
                child: Text(DateFormat('yyyy-MM-dd').format(from)),
              ),
              const Text('~'),
              TextButton(
                onPressed: () => choose(false),
                child: Text(DateFormat('yyyy-MM-dd').format(to)),
              ),
            ],
          ),
        Text('묶음', style: AppTextStyles.body2),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('사람별'),
              selected: by == 'person',
              onSelected: (_) => setState(() => by = 'person'),
            ),
            ChoiceChip(
              label: const Text('현장별'),
              selected: by == 'site',
              onSelected: (_) => setState(() => by = 'site'),
            ),
          ],
        ),
        if (error != null)
          Text(
            error!,
            style: AppTextStyles.body2.copyWith(color: AppColors.error),
          ),
      ],
    ),
  );
}
