import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/chat/chat_room_job_panel.dart';
import 'package:iljujob/presentation/chat/message_list.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 12-16 스토어 빌드 전 검사(Codex prebuild-review): 근무 시트 길·수락 급여 단위·월급 계약서 미리보기
void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  WorkConfirmation wc(String status, {String date = '2020-01-01', int wage = 20000, String? payType, String? contract}) =>
      WorkConfirmation.fromJson({
        'id': 7, 'chat_room_id': 1, 'job_id': 3, 'worker_id': 2, 'client_id': 1,
        'work_date': date, 'start_time': '09:00', 'end_time': '18:00', 'hourly_wage': wage,
        'pay_type': payType, 'status': status, 'contract_status': contract,
      });

  group('A·B 사장님 공고 줄: 근무 시트는 늘 열린다', () {
    Widget panel(WorkConfirmation? open, {bool completed = false, VoidCallback? onOpen, List<WorkConfirmation> all = const []}) =>
        MaterialApp(
          home: Scaffold(
            body: ChatRoomJobPanel(
              jobSource: const {'title': '홀', 'start_date': '2020-01-01', 'start_time': '09:00', 'end_time': '18:00'},
              userType: 'client',
              isConfirmed: true,
              isCompleted: completed,
              status: 'active',
              openWork: open,
              workConfirmationStatus: open?.status,
              workConfirmations: all,
              onOpenWork: onOpen,
              onMarkCompleted: () {},
            ),
          ),
        );

    testWidgets('끝 시각이 지났는데 출근 확인 전 — [근무 끝났어요] 옆에 근무 보기', (t) async {
      var opened = 0;
      await t.pumpWidget(panel(wc('accepted'), onOpen: () => opened++));
      expect(find.text('근무 끝났어요'), findsOneWidget);
      await t.tap(find.text('근무 보기'));
      expect(opened, 1);
    });

    testWidgets('완료 뒤에도 서명한 계약서가 있으면 근무·계약서 보기', (t) async {
      var opened = 0;
      final done = wc('completed', contract: 'signed');
      await t.pumpWidget(panel(null, completed: true, onOpen: () => opened++, all: [done]));
      await t.tap(find.text('근무·계약서 보기'));
      expect(opened, 1);
    });

    testWidgets('오른쪽 버튼이 이미 [근무 보기]면 두 번 보이지 않는다', (t) async {
      await t.pumpWidget(panel(wc('accepted', date: '2099-01-01'), onOpen: () {}));
      expect(find.text('근무 보기'), findsOneWidget);
    });
  });

  test('C 수락 완료 급여 칸: 약속 단위 그대로', () {
    expect(acceptedPayFact([wc('accepted', payType: '시급')]), ('시급', '20,000원 · 총 160,000원'));
    expect(acceptedPayFact([wc('accepted', wage: 2500000, payType: '월급')]), ('월급', '2,500,000원'));
    expect(acceptedPayFact([wc('accepted', wage: 160000, payType: '일급')]), ('일급', '160,000원'));
    expect(acceptedPayFact([wc('accepted', wage: 160000, payType: '일급'), wc('accepted', wage: 160000, payType: '일급')]),
        ('일급', '160,000원 · 2일 총 320,000원'));
  });

  testWidgets('D 월급 확정 근무에 계약서 붙이기 — 미리보기에 월급 금액·단위', (t) async {
    SharedPreferences.setMockInitialValues({});
    Map<String, dynamic>? sent;
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ProposeWorkConfirmationSheet(
            chatRoomId: 1, jobId: 3, workerId: 2,
            defaultWage: 2500000, payType: '월급',
            defaultDate: '2099-01-02', defaultStartTime: '09:00', defaultEndTime: '18:00',
            attachConfirmId: 7,
            onPropose: (_) {},
          ),
        ),
      ));
      await t.pumpAndSettle();
      final btn = find.text('계약서 미리보기');
      await t.ensureVisible(btn);
      await t.tap(btn);
      await t.pumpAndSettle();
    }, () => MockClient((r) async {
      if (r.url.path.endsWith('/api/contracts/profile')) {
        return http.Response.bytes(utf8.encode(jsonEncode({
          'complete': true,
          'profile': {'bizName': '가게', 'repName': '홍길동', 'bizNumber': '1234567890', 'bizAddress': '서울', 'payDay': '매월 10일', 'payMethod': '계좌이체'},
        })), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }
      if (r.url.path.endsWith('/api/contracts/preview')) {
        sent = jsonDecode(r.body) as Map<String, dynamic>;
        return http.Response.bytes(utf8.encode(jsonEncode({'message': '시험'})), 400, headers: {'content-type': 'application/json; charset=utf-8'});
      }
      return http.Response('{}', 404);
    }));
    expect(sent?['hourlyWage'], 2500000);
    expect(sent?['payType'], '월급');
  });
}
