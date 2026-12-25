import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart';
import 'package:iljujob/presentation/widgets/albailju_common.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('320pt 지원자 앱바에 내 공고로 가는 길이 보인다', (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: ApplicantManagementScreen()));
    await t.pump();
    expect(find.byType(AlbailjuAppBar), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlbailjuAppBar),
        matching: find.textContaining('내 공고', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });
}
