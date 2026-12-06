import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/chat/chat_room_controller.dart';
import 'package:iljujob/presentation/chat/checkin_request_sheet.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;
import 'package:shared_preferences/shared_preferences.dart';

class _Location extends GeolocatorPlatform {
  var permission = LocationPermission.deniedForever;
  var enabled = true;
  var timeout = false;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async => permission;
  @override
  Future<bool> isLocationServiceEnabled() async => enabled;
  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    if (timeout) throw TimeoutException('GPS');
    return Position(
      latitude: 37,
      longitude: 127,
      timestamp: DateTime.now(),
      accuracy: 10,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('ko_KR'));
  late _Location location;
  late ChatRoomController ctrl;
  setUp(() {
    SharedPreferences.setMockInitialValues({'token': 'test'});
    final previous = GeolocatorPlatform.instance;
    location = _Location();
    GeolocatorPlatform.instance = location;
    ctrl = ChatRoomController(chatRoomId: 7, jobInfo: {'id': 2});
    addTearDown(() {
      ctrl.dispose();
      GeolocatorPlatform.instance = previous;
    });
  });
  Map<String, dynamic> row([String? state]) => {
    'id': 9,
    'job_id': 2,
    'chat_room_id': 7,
    'worker_id': 4,
    'client_id': 5,
    'worker_name': '민지',
    'work_date': DateTime.now()
        .toUtc()
        .add(const Duration(hours: 9))
        .toIso8601String()
        .substring(0, 10),
    'start_time': '00:00',
    'end_time': '00:00',
    'status': 'accepted',
    if (state != null)
      'checkin_request': {
        'id': 13,
        'state': state,
        'reason': '위치 거부',
        'requested_at': '2026-12-06T00:03:00Z',
        'reject_reason': state == 'rejected' ? '시간을 확인해 주세요' : null,
      },
  };
  http.Response reply(Object data, [int status = 200]) => http.Response(
    jsonEncode(data),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  testWidgets('권한 거부 → 요청, 응답 실패는 대기로 보이지 않고 같은 번호로 재시도', (t) async {
    var fail = true;
    String? state;
    final keys = <String>[];
    final client = MockClient((r) async {
      if (r.method == 'GET') return reply([row(state)]);
      expect(r.url.path, '/api/work-confirmation/9/checkin-requests');
      final body = jsonDecode(r.body);
      expect(body['reason'], '위치 거부');
      keys.add(body['request_id']);
      if (fail) return reply({}, 503);
      state = 'pending';
      return reply({'id': 13}, 201);
    });
    await http.runWithClient(() async {
      ctrl.workConfirmations = [WorkConfirmation.fromJson(row())];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => ListenableBuilder(
                    listenable: ctrl,
                    builder: (_, _) {
                      final c = ctrl.workConfirmations.single;
                      return Column(
                        children: [
                          if (c.checkinRequest == null)
                            TextButton(
                              onPressed: () => runChatCheckin(context, ctrl, c),
                              child: const Text('출근 확인'),
                            ),
                          Expanded(
                            child: SingleChildScrollView(
                              child: WorkConfirmationCard(
                                confirm: c,
                                userType: 'worker',
                                onRetryCheckin:
                                    () => runChatCheckin(
                                      context,
                                      ctrl,
                                      c,
                                      retry: true,
                                    ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
            ),
          ),
        ),
      );
      Future<void> request() async {
        await t.tap(find.text('출근 확인'));
        await t.pumpAndSettle();
        expect(find.text('사장님께 출근 확인을 요청할까요?'), findsOneWidget);
        expect(find.text('위치 다시 확인'), findsOneWidget);
        expect(find.text('설정 열기'), findsOneWidget);
        await t.tap(find.text('출근 요청'));
        await t.pumpAndSettle();
      }

      await request();
      expect(find.textContaining('출근 요청했어요'), findsNothing);
      expect(find.text('출근 확인'), findsOneWidget);
      fail = false;
      await request();
      expect(find.text('09:03에 출근 요청했어요 · 사장님 확인을 기다려요'), findsOneWidget);
      expect(find.textContaining('도착하면 출근'), findsNothing);
      expect(keys[0], keys[1]);
      state = 'rejected';
      await ctrl.fetchWorkConfirmations();
      await t.pumpAndSettle();
      expect(find.text('출근 요청이 거절됐어요: 시간을 확인해 주세요'), findsOneWidget);
      await t.ensureVisible(find.text('다시 요청'));
      await t.tap(find.text('다시 요청'));
      await t.pumpAndSettle();
      expect(keys.length, 3);
      expect(keys.last, isNot(keys.first));
    }, () => client);
  });

  testWidgets('승인된 요청은 실제 출근 시각과 확인한 사람만 안내한다', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: WorkConfirmationCard(
      confirm: WorkConfirmation.fromJson({...row('approved'), 'status': 'checked_in'}), userType: 'worker',
    ))));
    expect(find.text('사장님이 09:03 출근을 확인했어요'), findsOneWidget);
    expect(find.textContaining('도착하면 출근'), findsNothing);
    expect(find.text('다시 요청'), findsNothing);
  });

  testWidgets('비시범 사장님 카드 승인과 거절 이유 필수', (t) async {
    final decisions = <Map>[];
    var refreshed = 0;
    await http.runWithClient(
      () async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: WorkConfirmationCard(
                  confirm: WorkConfirmation.fromJson(row('pending')),
                  userType: 'client',
                  onChanged: () => refreshed++,
                ),
              ),
            ),
          ),
        );
        expect(find.text('민지님이 09:03에 출근 요청했어요 · 위치 거부'), findsOneWidget);
        await t.tap(find.text('출근 맞아요'));
        await t.pumpAndSettle();
        expect(decisions.single, {'decision': 'approve'});
        await t.tap(find.text('거절'));
        await t.pumpAndSettle();
        final submit = find.widgetWithText(FilledButton, '거절');
        expect(t.widget<FilledButton>(submit).onPressed, isNull);
        expect(find.text('출근 요청 거절'), findsOneWidget);
        expect(find.text(keepWords('적은 이유는 알바생에게 보여요')), findsOneWidget);
        expect(t.widget<TextField>(find.byType(TextField)).maxLength, 200);
        await t.enterText(find.byType(TextField), '  아직 도착 전이에요  ');
        await t.pump();
        await t.tap(submit);
        await t.pumpAndSettle();
        expect(decisions.last, {'decision': 'reject', 'reason': '아직 도착 전이에요'});
        expect(refreshed, 2);
      },
      () => MockClient((r) async {
        expect(
          r.url.path,
          '/api/work-confirmation/9/checkin-requests/13/decision',
        );
        decisions.add(jsonDecode(r.body));
        return reply({});
      }),
    );
  });

  test('위치 권한·서비스·시간 초과와 서버 409 사유', () async {
    final w = WorkConfirmation.fromJson(row());
    location.permission = LocationPermission.denied;
    expect(await ctrl.checkinNow(w), (reason: '위치 거부', settings: false));
    location.permission = LocationPermission.whileInUse;
    location.enabled = false;
    expect((await ctrl.checkinNow(w))?.reason, '측정 실패');
    location.enabled = true;
    location.timeout = true;
    expect((await ctrl.checkinNow(w))?.reason, '측정 실패');
    location.timeout = false;
    for (final e
        in {
          'OUT_OF_RADIUS': '거리 밖',
          'LOW_GPS_ACCURACY': '정확도 낮음',
          'JOB_LOCATION_MISSING': '매장 위치 없음',
        }.entries) {
      await http.runWithClient(
        () async {
          expect((await ctrl.checkinNow(w))?.reason, e.value);
        },
        () => MockClient((r) async {
          expect(jsonDecode(r.body)['confirmation_id'], w.id);
          return reply({'message': e.key}, 409);
        }),
      );
    }
  });
}
