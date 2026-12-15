import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/utils/chat_stage.dart';

String? s(bool client, {bool p = true, bool a = false, bool c = false, bool today = false, bool ci = false}) =>
    chatCoachStep(isClient: client, hasProposal: p, accepted: a, contractSent: c, workToday: today, checkedIn: ci);

void main() {
  test('owner', () {
    expect(s(true, p: false), 'propose');
    expect(s(true), 'waiting');
    expect(s(true, a: true), 'contract');
    expect(s(true, a: true, c: true, today: true), 'workday');
    expect(s(true, a: true, c: true), isNull);
    expect(s(true, a: true, c: true, today: true, ci: true), isNull);
  });
  test('worker', () {
    expect(s(false, p: false), 'propose');
    expect(s(false), isNull);
    expect(s(false, a: true, today: true), 'workday');
    expect(s(false, a: true), isNull);
    expect(s(false, a: true, today: true, ci: true), isNull);
  });
}
