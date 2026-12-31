import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/presentation/phone_interview/phone_interview.dart';

import 'support.dart';

void main() {
  setUpAll(loadAppFonts);

  final nine = DateTime.utc(2027, 1, 1);
  test('한국 시각으로 자정·연말을 넘겨도 예약 날짜와 분을 그대로 표시한다', () {
    for (final hour in [0, 7, 8]) {
      final now = DateTime.utc(2027, 1, 1, hour - 9, 10);
      expect(callTimeText(nine.toIso8601String(), now: now), '오늘 오전 9시쯤');
    }
    expect(
      callTimeText(nine, now: DateTime.utc(2026, 12, 31, 14, 59)),
      '내일 오전 9시쯤',
    );
    expect(
      callTimeText(nine, now: DateTime.utc(2026, 12, 30, 3)),
      '1월 1일 오전 9시쯤',
    );
    expect(
      callTimeText('2027-01-01T09:30:00+09:00', now: nine),
      '오늘 오전 9시 30분쯤',
    );
    expect(callTimeText('2027-01-01T03:00:00Z', now: nine), '오늘 오후 12시쯤');
    expect(callTimeText(nine.add(const Duration(minutes: 2)), now: nine), '곧');
    expect(callTimeText(nine, now: nine.add(const Duration(seconds: 10))), '곧');
    expect(
      callTimeText(nine, now: nine.add(const Duration(minutes: 4))),
      '예약된 시간에',
    );
    expect(
      callTimeText(nine, now: nine.add(const Duration(hours: 2))),
      '예약된 시간에',
    );
    expect(callTimeText(null, now: nine), '예약된 시간에');
    expect(callTimeText('broken', now: nine), '예약된 시간에');
  });

  test('신청 전 안내와 30분 뒤 선택도 실제 발신 가능 시간에 맞춘다', () {
    DateTime at(int hour, int minute) => DateTime.utc(2027, 1, 1, hour, minute);
    expect(interviewNotice(at(8, 59)), contains('오늘 오전 9시'));
    expect(interviewNotice(at(9, 0)), contains('약 2분 뒤'));
    expect(interviewNotice(at(20, 47)), contains('약 2분 뒤'));
    expect(interviewNotice(at(20, 48)), contains('내일 오전 9시'));
    expect(canDelayInterview(at(20, 19)), isTrue);
    expect(canDelayInterview(at(20, 20)), isFalse);
    expect(canDelayInterview(at(8, 58)), isFalse);
  });

  for (final (width, height, scale) in [
    (390.0, 844.0, 1.0),
    (320.0, 568.0, 1.3),
  ]) {
    for (final (name, hour, minute, expected) in [
      ('morning', 7, 0, '오늘 오전 9시쯤'),
      ('soon', 8, 58, '오늘 오전 9시쯤'),
      ('night', -1, 50, '내일 오전 9시쯤'),
      ('day', 13, 0, '곧 전화가 와요'),
    ]) {
      testWidgets('예약 유지와 채팅 전환 $name $width', (t) async {
        final chosen = <String>[];
        await runScreen(
          t,
          () => Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: Builder(
                builder:
                    (context) => TextButton(
                      onPressed:
                          () => showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            builder:
                                (_) => PhoneInterviewWhenSheet(
                                  scheduledAt:
                                      name == 'day'
                                          ? DateTime.utc(2027, 1, 1, 4, 2)
                                          : nine,
                                  now: DateTime.utc(
                                    2027,
                                    1,
                                    1,
                                    hour - 9,
                                    minute,
                                  ),
                                  sending: false,
                                  onChoose: chosen.add,
                                ),
                          ),
                      child: const Text('열기'),
                    ),
              ),
            ),
          ),
          (_) => null,
          () async {
            await t.tap(find.text('열기'));
            await settle(t);
            expect(find.textContaining(expected).hitTestable(), findsOneWidget);
            await shot(t, '$name-${width.toInt()}');
            expect(find.textContaining('미국 구글').hitTestable(), findsOneWidget);
            expect(find.text('채팅으로 답할게요').hitTestable(), findsOneWidget);
            if (name == 'day') {
              expect(find.text('그때 받을게요'), findsNothing);
              expect(find.text('30분 뒤에').hitTestable(), findsOneWidget);
              await t.tap(find.text('지금 받을게요').hitTestable());
              expect(chosen, ['now']);
              return;
            }
            expect(find.text('지금 받을게요'), findsNothing);
            expect(find.text('30분 뒤에'), findsNothing);
            await settle(t);
            await t.tap(find.text('그때 받을게요').hitTestable());
            await settle(t);
            expect(chosen, isEmpty);
            await t.tap(find.text('열기'));
            await settle(t);
            await t.ensureVisible(find.text('채팅으로 답할게요'));
            await settle(t);
            await t.tap(find.text('채팅으로 답할게요').hitTestable());
            await settle(t);
            expect(chosen, ['chat']);
          },
          width: width,
          height: height,
          scale: scale,
        );
      });
    }
  }
}
