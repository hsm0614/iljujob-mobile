import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/onboarding_screen.dart';

Job _job(
  String id, {
  DateTime? start,
  DateTime? publish,
  DateTime? expires,
  String status = 'open',
  String category = '카페',
  double lat = 37.5,
  double lng = 127.0,
}) => Job(
  id: id,
  title: 't$id',
  location: '',
  locationCity: '',
  pay: '12000',
  payType: '시급',
  startTime: '09:00',
  endTime: '18:00',
  category: category,
  lat: lat,
  lng: lng,
  status: status,
  isSameDayPay: false,
  isCertifiedCompany: false,
  startDate: start,
  publishAt: publish,
  expiresAt: expires,
);

void main() {
  final now = DateTime.utc(2026, 12, 16, 1); // KST 10:00

  test('위치 없으면 전국 기준, 오늘 시작 수와 최신 2개', () {
    final jobs = [
      _job('1', start: DateTime.utc(2026, 12, 15, 15)),
      _job('2'),
      _job('3', status: 'closed'),
    ];
    final p = onboardingPreview(jobs, now);
    expect(p.total, 2);
    expect(p.today, 1);
    expect(p.top.length, 2);
  });

  test('위치 있으면 10km 안만 세고 가까운 순', () {
    final jobs = [
      _job('1', lat: 37.55),
      _job('2', lat: 37.501),
      _job('3', lat: 38.5),
    ];
    final p = onboardingPreview(jobs, now, lat: 37.5, lng: 127.0);
    expect(p.total, 2);
    expect(p.top.first.id, '2');
  });

  test('가까운 건설일용보다 조금 먼 카페 공고가 먼저', () {
    final jobs = [
      _job('1', category: '건설·일용', lat: 37.501),
      _job('2', lat: 37.52),
    ];
    final p = onboardingPreview(jobs, now, lat: 37.5, lng: 127.0);
    expect(p.top.first.id, '2');
  });

  test('publishAt 최신순 정확히 두 개(섞어 넣어도)', () {
    DateTime h(int n) => DateTime.utc(2026, 12, 15, n);
    final jobs = [
      _job('a', publish: h(1)),
      _job('b', publish: h(9)),
      _job('c', publish: h(5)),
      _job('d', publish: h(7)),
    ];
    expect(
      [for (final j in onboardingPreview(jobs, now).top) j.id],
      ['b', 'd'],
    );
  });

  test('마감·예약·삭제·만료 공고는 센 것에서 뺀다', () {
    final jobs = [
      _job('ok'),
      _job('x1', status: 'deleted'),
      _job('x2', status: 'closed'),
      _job('x3', expires: DateTime.utc(2026, 12, 16, 0)),
      _job('x4', publish: DateTime.utc(2026, 12, 17)),
    ];
    final p = onboardingPreview(jobs, now);
    expect(p.total, 1);
    expect(p.top.single.id, 'ok');
  });

  test('오늘은 KST 자정 경계: 어제·내일 시작은 오늘이 아니다', () {
    final starts = {
      'prev': DateTime.utc(2026, 12, 14, 15), // KST 12-15 00:00
      'today': DateTime.utc(2026, 12, 15, 15), // KST 12-16 00:00
      'next': DateTime.utc(2026, 12, 16, 15), // KST 12-17 00:00
    };
    final counted = [
      for (final e in starts.entries)
        if (onboardingPreview([_job(e.key, start: e.value)], now).today == 1)
          e.key,
    ];
    expect(counted, ['today']);
  });

  Future<void> pumpAt(WidgetTester t, double w, double h) async {
    t.view.physicalSize = Size(w, h);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final top = [_job('1'), _job('2')];
    await t.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(
          previewForTest: (
            total: 12,
            today: 3,
            top: top,
            near: true,
            capped: false,
          ),
        ),
      ),
    );
  }

  testWidgets('390x844: 미리보기와 역할 카드 둘이 한 화면에 들어온다', (t) async {
    await pumpAt(t, 390, 844);
    expect(t.takeException(), isNull);
    const screen = Rect.fromLTWH(0, 0, 390, 844);
    final header = find.textContaining('지금 근처 공고 12개');
    expect(header, findsOneWidget);
    final card =
        find.ancestor(of: header, matching: find.byType(Container)).first;
    expect(screen.contains(t.getRect(card).topLeft), isTrue);
    expect(screen.contains(t.getRect(card).bottomRight), isTrue);
    for (final title in ['일자리를 찾아요', '사람을 구해요']) {
      final row =
          find
              .ancestor(of: find.text(title), matching: find.byType(InkWell))
              .first;
      final r = t.getRect(row);
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.top, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(390));
      expect(r.bottom, lessThanOrEqualTo(844));
    }
    expect(
      t.getRect(find.text('사람을 구해요')).bottom,
      lessThan(t.getRect(find.text('가입 없이 공고 먼저 볼게요')).top),
    );
  });

  testWidgets('320x568: 넘치지 않고 스크롤로 역할 카드에 닿는다', (t) async {
    await pumpAt(t, 320, 568);
    await t.scrollUntilVisible(
      find.text('사람을 구해요'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(t.takeException(), isNull);
  });
}
