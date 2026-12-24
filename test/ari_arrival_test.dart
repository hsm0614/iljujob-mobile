import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/presentation/ari/arrival_prompt.dart';

void main() {
  final shift = {
    'status': 'active',
    'answer': 'yes',
    'confirmation_id': 2,
    'work_status': 'accepted',
    'slot': {
      'work_date': '2026-12-25',
      'start_time': '12:00',
      'end_time': '21:00',
    },
  };
  test('수락은 전날 응답이 아니고, 당일 출발은 도착이 아니다', () {
    final before = DateTime.parse('2026-12-24T23:30+09:00');
    final due = DateTime.parse('2026-12-25T09:00+09:00');
    expect(arrivalPrompt(shift, now: before), '내일 오실 수 있어요?');
    final replied = {...shift, 'work_status': 'day_before_confirmed'};
    expect(arrivalPrompt(replied, now: before), isNull);
    expect(
      arrivalPrompt(replied, now: due.subtract(const Duration(seconds: 1))),
      isNull,
    );
    expect(arrivalPrompt(replied, now: due), '출발해요');
    expect(
      arrivalPrompt(replied, now: due.add(const Duration(hours: 3))),
      isNull,
    );
    for (final patch in [
      {'work_status': 'day_of_confirmed'},
      {'status': 'closed'},
      {'answer': 'no'},
      {'time_mismatch': true},
      {
        'record': {'in_at': '2026-12-25'},
      },
      {'confirmation_id': null},
    ]) {
      expect(arrivalPrompt({...shift, ...patch}, now: due), isNull);
    }
  });
}
