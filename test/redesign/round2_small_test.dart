// 개편 2차(#2265) 남은 작은 것들: 작은 화면의 근무 정보 되풀이, 답할 제안 먼저, 금액 위치. 가상 예시.
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/presentation/ari/ari_assignment_screen.dart';
import 'package:iljujob/presentation/chat/chat_room_controller.dart';
import 'package:iljujob/presentation/chat/chat_room_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/my_applied_jobs_screen.dart';
import 'package:provider/provider.dart';

import 'chat_room_test.dart' show Room, wc, d1;
import 'support.dart';

String _at(String hm) => DateTime.parse('${dayAfter(-1)}T$hm:00+09:00').toUtc().toIso8601String();
Map<String, dynamic> _job(int id, String title, int from, Map<String, dynamic> more) => {
  'id': id, 'client_id': 2, 'worker_id': 3, 'title': title, 'company': '모아기획', 'company_name': '모아기획', 'category': '안내', 'pay': '15000',
  'pay_type': '시급', 'location': '서울 송파구 잠실동', 'start_date': dayAfter(from), 'end_date': dayAfter(from), 'start_time': '11:00',
  'end_time': '18:00', 'status': 'active', 'description': '안내', 'created_at': DateTime.now().toUtc().toIso8601String(), ...more,
};

void main() {
  setUpAll(loadAppFonts);
  for (final (w, h, sc) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    final n = w.toInt();

    testWidgets('알바생 확정 대화방: 날짜·시간은 근무 카드에 한 번 $n', (t) async {
      final room = Room('worker', work: [wc(1, d1, 'accepted', group: null)], confirmed: true);
      await runScreen(t, () => ChangeNotifierProvider<ChatRoomController>.value(value: room, child: ChatRoomView(jobInfo: room.jobInfo)), (_) => {}, () async {
        expect(find.textContaining('18:40', findRichText: true), findsOneWidget);
        expect(find.textContaining('도착하면 여기서'), findsOneWidget);
        await shot(t, '대화방-알바생-확정_$n');
      }, width: w, height: h, scale: sc, prefs: {'userId': 5, 'userType': 'worker'});
    });

    testWidgets('지원 내역: 다음 근무가 있어도 답할 제안이 맨 위 $n', (t) async {
      await runScreen(t, () => MyAppliedJobsScreen(onGoHome: () {}), (r) {
        if (r.url.path.endsWith('/applications/my-jobs')) {
          return [
            for (final (i, s) in ['proposed', 'accepted'].indexed)
              _job(i + 1, ['잠실 팝업 안내', '코엑스 전시 안내'][i], 16 + i, {'work_status': s, 'applied_at': '2026-12-24T03:00:00.000Z', 'work_days': [{'date': dayAfter(16 + i), 'status': s}]}),
          ];
        }
        return r.url.path.endsWith('/bookmark/list') ? [] : null;
      }, () async {
        await settle(t);
        final offer = t.getTopLeft(find.text('답할 근무 제안 1건')).dy;
        expect(offer, lessThan(t.getTopLeft(find.text('다음 근무')).dy));
        await shot(t, '지원-내역-제안-먼저_$n');
      }, width: w, height: h, scale: sc, prefs: {'userId': 3, 'userType': 'worker', 'accessToken': 'mock'});
    });

    testWidgets('내 출퇴근: 기본급 참고가 첫 화면에 $n', (t) async {
      await runScreen(t, () => const AriAssignmentScreen(id: 1), (r) => r.url.path.endsWith('/assignments/1')
          ? {
              'id': 1, 'status': 'active', 'state': 'confirmed', 'answer': 'yes', 'confirmation_id': 7, 'company_name': '모아기획',
              'slot': {'id': 3, 'job_id': 4, 'work_date': dayAfter(-1), 'start_time': '11:00', 'end_time': '18:00', 'place': '잠실', 'kind': 'job', 'status': 'open'},
              'staff': {'id': 5, 'name': '박이든', 'has_app': true},
              'record': {
                'in_at': _at('11:00'), 'out_at': _at('18:00'), 'break_min': 30, 'version': 3, 'state': 'confirmed', 'worker_ok_at': _at('18:10'),
                'owner_ok_at': _at('18:40'), 'work_min': 390, 'pay_krw': 97500,
                'pay': {'paid_min': 390, 'scheduled_min': 390, 'outside_min': 0, 'outside_ok': null},
              },
              'punches': [], 'corrections': [], 'offers': [],
            }
          : (r.url.path.contains('/inquir') ? [] : {}), () async {
        expect(find.text('기본급 참고 97,500원').hitTestable(), findsOneWidget);
        await shot(t, '내-출퇴근-금액_$n');
      }, width: w, height: h, scale: sc, prefs: {'userId': 3, 'userType': 'worker'});
    });
  }
}
