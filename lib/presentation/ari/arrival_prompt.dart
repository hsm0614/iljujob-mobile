/// 채용 수락 때 자동으로 생기는 배정의 yes는 전날/당일 답변이 아니다.
String? arrivalPrompt(Map a, {DateTime? now}) {
  if (a['status'] != 'active' ||
      a['answer'] == 'no' ||
      a['confirmation_id'] == null ||
      (a['record'] as Map?)?['in_at'] != null ||
      a['time_mismatch'] == true)
    return null;
  final slot = a['slot'] as Map?;
  if (slot == null || slot['start_time'] == slot['end_time']) return null;
  final status = a['work_status'];
  final date = slot['work_date'];
  final kst = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 9));
  final tomorrow = kst
      .add(const Duration(days: 1))
      .toIso8601String()
      .substring(0, 10);
  final today = kst.toIso8601String().substring(0, 10);
  if (date == tomorrow && (status == 'accepted' || status == 'scheduled'))
    return '내일 오실 수 있어요?';
  if (date != today ||
      !const {'accepted', 'scheduled', 'day_before_confirmed'}.contains(status))
    return null;
  final start = DateTime.tryParse('${date}T${slot['start_time']}Z');
  if (start == null ||
      !kst.isBefore(start) ||
      start.difference(kst) > const Duration(hours: 3))
    return null;
  return '출발해요';
}
