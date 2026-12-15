import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/utils/desired_work_match.dart';

void main() {
  test('희망 업종 매칭', () {
    expect(matchesDesiredWork('음식점·카페 > 홀서빙', ['서빙']), isTrue);
    expect(matchesDesiredWork('카페', ['카페·바리스타']), isTrue);
    expect(matchesDesiredWork('건설일용', ['서빙']), isFalse);
    expect(matchesDesiredWork('음식점 > 홀서빙', []), isFalse);
  });
}
