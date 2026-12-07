part of 'work_tab.dart';

List<BoardJson> _weekDays(BoardJson data) {
  final records = boardRows(data['records']);
  if (records.isNotEmpty) return records;
  final direct = boardRows(data['days']);
  if (direct.isNotEmpty) return direct;
  return [
    for (final p in boardRows(data['people']))
      for (final d in boardRows(p['days'])) {'name': p['name'], ...d},
  ];
}

class WeekRecordsScreen extends StatefulWidget {
  final AriBoardService service;
  final String monday;
  const WeekRecordsScreen({
    super.key,
    required this.service,
    required this.monday,
  });

  @override
  State<WeekRecordsScreen> createState() => _WeekRecordsScreenState();
}

class _WeekRecordsScreenState extends State<WeekRecordsScreen> {
  late Future<BoardJson> pending = widget.service.weekRecords(widget.monday);
  final expanded = <Object?>{};
  bool busy = false;
  String? result;

  void reload() =>
      setState(() => pending = widget.service.weekRecords(widget.monday));

  Future<void> confirm(List<BoardJson> days) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final items = [
        for (final d in days)
          if (d['confirmable'] == true)
            {'id': d['id'], 'rec_version': d['rec_version']},
      ];
      var confirmed = 0;
      for (var i = 0; i < items.length; i += 100) {
        final end = i + 100 < items.length ? i + 100 : items.length;
        final response = await widget.service.confirmRecords(
          items.sublist(i, end),
        );
        confirmed += boardRows(response['confirmed']).length;
      }
      final remaining = days.length - confirmed;
      if (!mounted) return;
      setState(() => result = '$confirmed건 확인했어요 · $remaining건은 위에서 봐 주세요');
      reload();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  int workedDays(BoardJson person) {
    final dates =
        boardRows(person['days'])
            .where((d) => d['in_at'] != null)
            .map((d) => d['work_date'])
            .whereType<String>()
            .toSet();
    final reported = person['worked_days'] as int? ?? 0;
    return dates.length > reported ? dates.length : reported;
  }

  Widget dayRow(BoardJson d) {
    final reasons =
        (d['reasons'] as List?)?.map((e) => '$e').toList() ?? const <String>[];
    final id = (d['id'] as num?)?.toInt();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        '${d['name'] ?? ''} · ${_shortDay(d['work_date'])}',
        style: AppTextStyles.body2,
      ),
      subtitle: Text(
        [
          '${d['start_time'] ?? ''}~${d['end_time'] ?? ''}',
          if (reasons.isNotEmpty) reasons.join(' · '),
          if (d['overdue'] == true) '확인 기한 지남',
        ].join(' · '),
        style: AppTextStyles.caption,
      ),
      trailing:
          id == null
              ? null
              : TextButton(
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => AriAssignmentScreen(id: id),
                    ),
                  );
                  reload();
                },
                child: const Text('기록 보기'),
              ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('지난주 확인')),
    body: FutureBuilder<BoardJson>(
      future: pending,
      builder: (context, snap) {
        if (!snap.hasData)
          return snap.hasError
              ? Center(
                child: TextButton(
                  onPressed: reload,
                  child: const Text('다시 불러오기'),
                ),
              )
              : const AppSkeletonList();
        final data = snap.requireData;
        final days = _weekDays(data);
        final needs =
            days
                .where((d) => (d['reasons'] as List?)?.isNotEmpty == true)
                .toList();
        final confirmable =
            days.where((d) => d['confirmable'] == true).toList();
        final people = boardRows(data['people']);
        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _card([
                    Text(
                      result ?? '지난주 기록을 확인해 주세요.',
                      style: AppTextStyles.body2,
                    ),
                    const Text('확인을 안 하셔도 저절로 확정되지 않아요.'),
                  ]),
                  if (needs.isNotEmpty)
                    _card([
                      _heading('먼저 볼 것'),
                      for (final d in needs) dayRow(d),
                    ]),
                  _heading('사람별 기록'),
                  for (final p in people) ...[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        "${p['name'] ?? ''} · ${workedDays(p)}일 · ${ariMinutes(p['work_min'] ?? 0)}",
                        style: AppTextStyles.body2,
                      ),
                      trailing: Icon(
                        expanded.contains(p['staff_id'])
                            ? Icons.expand_less
                            : Icons.expand_more,
                      ),
                      onTap:
                          () => setState(
                            () =>
                                expanded.contains(p['staff_id'])
                                    ? expanded.remove(p['staff_id'])
                                    : expanded.add(p['staff_id']),
                          ),
                    ),
                    if (expanded.contains(p['staff_id']))
                      for (final d in boardRows(p['days']))
                        dayRow({'name': p['name'], ...d}),
                  ],
                ],
              ),
            ),
            if (confirmable.isNotEmpty)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: AppPrimaryButton(
                    label: '나머지 ${confirmable.length}건 모두 맞아요',
                    onPressed:
                        confirmable.isEmpty || busy
                            ? null
                            : () => confirm(days),
                    loading: busy,
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
