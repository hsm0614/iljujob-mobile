import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_main_screen.dart';

void main() {
  testWidgets('오늘 근무 가능 스위치를 켜도 안내 한 줄은 그대로다', (t) async {
    var available = false;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (_, change) => TodayAvailabilitySwitch(value: available,
        onChanged: (next) => change(() => available = next)),
    ))));
    await t.tap(find.text('오늘 근무 가능'));
    await t.pumpAndSettle();
    expect(available, isTrue);
    expect(find.text('켜면 근처 사장님이 지도에서 볼 수 있어요.'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });
  test('동네 한 낱말', () {
    expect(areaOf('경북 구미시 공단동 123'), '구미시');
    expect(areaOf('울산광역시 남구 삼산동'), '남구');
    expect(areaOf('경기 안산시 단원구 고잔동'), '단원구');
    expect(areaOf('울산광역시'), '');
  });
  test('오늘·내일', () {
    final now = DateTime(2026, 12, 5, 23, 50);
    expect(dayWord(DateTime(2026, 12, 5), now), '오늘');
    expect(dayWord(DateTime(2026, 12, 6), now), '내일');
    expect(dayWord(DateTime(2026, 12, 7), now), isNull);
  });
  test('공고 근무일(UTC로 들고 있는 KST 자정)도 하루 밀리지 않는다', () {
    final now = DateTime(2026, 12, 5, 10);
    // Job.fromJson 이 '2026-12-06' 을 이렇게 들고 있다
    final tomorrowKst = DateTime(2026, 12, 6).toUtc();
    expect(dayWord(tomorrowKst, now), '내일');
  });
}
