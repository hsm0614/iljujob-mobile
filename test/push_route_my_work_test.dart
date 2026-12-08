import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/main.dart';

void main() {
  test('출근 확인 푸시 route my_work → 알바생 내 근무 탭(0), 다른 푸시는 건드리지 않음', () {
    expect(workerTabForPush({'route': 'my_work', 'assignmentId': '5', 'confirmId': '7'}), 0);
    expect(workerTabForPush({'type': 'chat', 'roomId': '3'}), isNull);
  });
}
