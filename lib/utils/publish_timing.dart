/// 공고 공개·알림 시각 안내용. 서버 규칙을 그대로 옮긴 것이다 — 바뀌면 같이 고칠 것.
///  - 무료 공개: 등록 + 12시간 (`lib/jobPostPolicy.js` FREE_PUBLISH_DELAY_HOURS)
///  - 자동 알림: 08~20시는 즉시, 그 외와 무료 공고는 오전 9시 배치
///    (`utils/aiPush.js` NIGHT_START/END, `schedulers/pushScheduler.js`)
///
/// 시각은 전부 KST 벽시계 값으로 다룬다(기기 타임존 무관).
DateTime kstNow() => DateTime.now().toUtc().add(const Duration(hours: 9));

DateTime freePublishAt(DateTime nowKst) =>
    nowKst.add(const Duration(hours: 12));

/// 단기 공고의 마지막 근무 시각. 서버 jobPostPolicy와 같은 KST 벽시계.
DateTime shiftEndKst({
  required DateTime startDay,
  DateTime? endDay,
  required int startMinute,
  required int endMinute,
  required bool negotiable,
}) {
  final last = endDay ?? startDay;
  final day = DateTime.utc(last.year, last.month, last.day);
  if (negotiable) return day.add(const Duration(hours: 23, minutes: 59));
  final sameDay =
      day == DateTime.utc(startDay.year, startDay.month, startDay.day);
  final overnight = sameDay && endMinute <= startMinute;
  return day.add(Duration(days: overnight ? 1 : 0, minutes: endMinute));
}

/// 당일 한 번의 근무는 시작 전, 시간 협의 공고는 종료 전까지 공개해야 한다.
bool delayedPostTooLate({required DateTime? startKst, required DateTime? endKst, required DateTime nowKst}) {
  final cutoff = startKst ?? endKst;
  return cutoff != null && !freePublishAt(nowKst).isBefore(cutoff);
}

String? publishTimingError({
  required DateTime nowKst,
  required DateTime? endKst,
  required String? choice,
  DateTime? scheduledKst,
}) {
  if (endKst == null || choice == null) return null;
  if (!nowKst.isBefore(endKst)) return '이미 끝난 근무예요. 날짜와 시간을 다시 선택해 주세요.';
  if (choice == 'free' || choice == 'sub_many') {
    if (!freePublishAt(nowKst).isBefore(endKst)) {
      return '12시간 뒤에는 근무가 끝나요. 일정을 바꾸거나 바로 공개를 선택해 주세요.';
    }
  } else if (scheduledKst != null && !scheduledKst.isBefore(endKst)) {
    return '근무가 끝나기 전으로 공개 예약 시간을 바꿔 주세요.';
  }
  return null;
}

/// 공개 시각 이후 첫 오전 9시. 무료 공고의 첫 알림.
DateTime freeFirstPushAt(DateTime publishKst) {
  final nine = DateTime.utc(
    publishKst.year,
    publishKst.month,
    publishKst.day,
    9,
  );
  return publishKst.isAfter(nine) ? nine.add(const Duration(days: 1)) : nine;
}

/// 유료 공고 첫 알림이 지금 나가는지(야간이면 오전 9시로 밀린다).
bool paidPushesNow(DateTime nowKst) => nowKst.hour >= 8 && nowKst.hour < 21;

/// 다음 달 1일. 무료 한도가 다시 채워지는 날.
DateTime nextFreeResetAt(DateTime nowKst) =>
    DateTime.utc(nowKst.year, nowKst.month + 1, 1);

/// '오늘 오후 3시', '내일 오전 2시 30분', '10월 16일 오전 9시'
String kstWhenLabel(DateTime t, DateTime nowKst) {
  final today = DateTime.utc(nowKst.year, nowKst.month, nowKst.day);
  final days = DateTime.utc(t.year, t.month, t.day).difference(today).inDays;
  final day =
      days == 0
          ? '오늘'
          : days == 1
          ? '내일'
          : '${t.month}월 ${t.day}일';
  final ampm = t.hour < 12 ? '오전' : '오후';
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final min = t.minute == 0 ? '' : ' ${t.minute}분';
  return '$day $ampm $h시$min';
}

/// 표 칸용 짧은 형태: '오늘 15:00', '내일 03:00', '10/16 09:00'
String kstWhenShort(DateTime t, DateTime nowKst) {
  final today = DateTime.utc(nowKst.year, nowKst.month, nowKst.day);
  final days = DateTime.utc(t.year, t.month, t.day).difference(today).inDays;
  final day =
      days == 0
          ? '오늘'
          : days == 1
          ? '내일'
          : '${t.month}/${t.day}';
  String two(int v) => v.toString().padLeft(2, '0');
  return '$day ${two(t.hour)}:${two(t.minute)}';
}
