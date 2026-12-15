import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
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

  group('coachPick', () {
    final now = DateTime(2026, 12, 15, 10);
    WorkConfirmation wc(int id, String date, String status, {String? contract}) => WorkConfirmation(
          id: id, chatRoomId: 1, jobId: 1, workerId: 2, clientId: 3, workDate: date,
          startTime: '09:00', endTime: '18:00', hourlyWage: 10000, status: status, contractStatus: contract,
        );
    ({WorkConfirmation? target, String? step}) pick(List<WorkConfirmation> l, {bool ci = false}) =>
        coachPick(l, isClient: true, checkedIn: ci, now: now);

    test('pending first, accepted today second -> accepted today', () {
      final r = pick([wc(1, '2026-12-20', 'proposed'), wc(2, '2026-12-15', 'accepted')]);
      expect(r.target!.id, 2);
      expect(r.step, 'contract');
    });
    test('cancelled and past accepted ignored', () {
      expect(pick([wc(1, '2026-12-20', 'cancelled'), wc(2, '2026-12-10', 'accepted')]).step, 'propose');
      final r = pick([wc(2, '2026-12-10', 'accepted'), wc(3, '2026-12-18', 'accepted')]);
      expect(r.target!.id, 3);
    });
    test('only pending proposal -> waiting', () {
      expect(pick([wc(1, '2026-12-20', 'proposed')]).step, 'waiting');
    });
    test('contract sent counts only pending/signed', () {
      expect(pick([wc(1, '2026-12-15', 'accepted', contract: 'client_signed')]).step, 'workday');
      expect(pick([wc(1, '2026-12-15', 'accepted', contract: 'signed')]).step, 'workday');
      expect(pick([wc(1, '2026-12-15', 'accepted', contract: 'void')]).step, 'contract');
      expect(pick([wc(1, '2026-12-18', 'accepted', contract: 'signed')]).step, isNull);
    });
    test('arrived via isArrived', () {
      expect(pick([wc(1, '2026-12-15', 'checked_in', contract: 'signed')]).step, isNull);
      expect(pick([wc(1, '2026-12-15', 'accepted', contract: 'signed')], ci: true).step, isNull);
    });
  });
}
