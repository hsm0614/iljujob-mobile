import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_main_screen.dart';

void main() {
  test('첫 홈 반경은 공고 3개 이상인 가장 작은 값', () {
    expect(pickFirstHomeRadiusKm([1, 2, 4.9]), 5);
    expect(pickFirstHomeRadiusKm([1, 2, 8]), 10);
    expect(pickFirstHomeRadiusKm([1, 12, 40]), 30);
    expect(pickFirstHomeRadiusKm([]), 30);
  });
}
