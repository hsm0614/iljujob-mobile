import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/data/services/ari_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('직접 근무 시급을 요청 본문에 넣고 빈 값은 생략한다', () async {
    SharedPreferences.setMockInitialValues({'token': 'test'});
    final bodies = <Map>[];
    await http.runWithClient(() async {
      await AriService.createSlot(workDate: '2026-12-07', start: '09:00', end: '18:00', hourlyWage: 12000);
      await AriService.createSlot(workDate: '2026-12-07', start: '09:00', end: '18:00');
    }, () => MockClient((r) async {
      bodies.add(jsonDecode(r.body) as Map);
      return http.Response('{}', 200, headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    expect(bodies[0]['hourly_wage'], 12000);
    expect(bodies[1].containsKey('hourly_wage'), false);
  });
}
