/// 희망 업종(가입 때 고른 값) → 공고 업종 문자열에 들어 있는 낱말
const Map<String, List<String>> desiredWorkKeywords = {
  '서빙': ['홀서빙', '서빙'],
  '주방보조': ['주방'],
  '카페·바리스타': ['카페', '바리스타'],
  '포장': ['포장', '검품'],
  '상하차': ['상하차', '택배'],
  '물류센터': ['물류'],
  '매장판매': ['판매', '편의점', '마트'],
  '행사스태프': ['행사', '시식'],
  '사무보조': ['사무'],
  '청소': ['청소'],
};

/// 추천순에서 희망 업종 공고를 앞으로 당기는 거리(km)
const double kDesiredBoostKm = 1.0;

bool matchesDesiredWork(String category, Iterable<String> desired) {
  for (final d in desired) {
    for (final k in desiredWorkKeywords[d] ?? [d]) {
      if (k.isNotEmpty && category.contains(k)) return true;
    }
  }
  return false;
}

/// 한 카드 칩은 신호 배지 포함 2개. 넘치면 '첫 지원 가능' → '내가 고른 일' → 업종 순으로 뺀다.
/// [tags]는 업종·내가 고른 일·첫 지원 가능 순서.
List<String> capCardChips({required int badgeCount, required List<String> tags}) {
  final out = [...tags];
  final room = (2 - badgeCount).clamp(0, 2);
  while (out.length > room) {
    out.removeLast();
  }
  return out;
}
