import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/config/app_theme.dart';

void main() {
  testWidgets('시트를 열고 닫아도 아래 화면의 크기가 유지된다', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showModalBottomSheet(
              context: context, builder: (_) => const Text('시트'),
            ),
            child: const Text('열기'),
          ),
        ),
      ),
    ));
    final page = find.byType(Scaffold);
    final bounds = t.getRect(page);
    await t.tap(find.text('열기'));
    await t.pumpAndSettle();
    expect(find.text('시트'), findsOneWidget);
    expect(t.getRect(page), bounds);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(find.text('시트'), findsNothing);
    expect(t.getRect(page), bounds);
  });
}
