import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/presentation/ari/ari_assignment_screen.dart';
import 'package:iljujob/presentation/widgets/albailju_common.dart';
import 'package:iljujob/presentation/ari/ari_owner_screens.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('퇴근 누락은 시간을 정한 뒤에 확인을 요청한다', (t) async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient(
      (request) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'id': 1,
            'status': 'active',
            'answer': 'yes',
            'missing_out': true,
            'confirmation_id': 7,
            'slot': {'work_date': '2026-12-06', 'start_time': '22:00', 'end_time': '02:00'},
            'record': {'state': 'needs_check', 'in_at': '2026-12-06T13:00:00Z'},
          }),
        ),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: AriAssignmentScreen(id: 1)));
      await t.pumpAndSettle();
      expect(find.byType(AlbailjuAppBar), findsOneWidget);
      expect(find.text('퇴근 시간이 비었어요'), findsOneWidget);
      await t.tap(find.text('퇴근 시간 적기'));
      await t.pumpAndSettle();
      expect(find.text('퇴근 시간'), findsNWidgets(2));
      expect(t.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, '확인 요청')).onPressed, isNull);
      await t.tap(find.text('비어 있어요'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('로 정하기'));
      await t.pumpAndSettle();
      expect(t.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, '확인 요청')).onPressed, isNotNull);
    }, () => client);
  });
  testWidgets('알바생 근무 조회 실패 뒤 다시 불러온다', (t) async {
    var reads = 0;
    SharedPreferences.setMockInitialValues({});
    await http.runWithClient(
      () async {
        await t.pumpWidget(const MaterialApp(home: Scaffold(body: AriWorkerLine())));
        await t.pumpAndSettle();
        await t.tap(find.text('다시 불러오기'));
        await t.pumpAndSettle();
        expect(reads, 2);
        expect(find.text('다시 불러오기'), findsNothing);
      },
      () => MockClient((_) async => ++reads == 1 ? http.Response('{}', 503) : http.Response('{"assignments":[]}', 200)),
    );
  });
}
