# 알바일주 Flutter 작업 규칙

> 이 저장소는 공개다. 키·비밀번호·DB 접속 정보·서버 주소를 넣지 않는다. 공통 권한·DB·시간 규칙은 워크스페이스 루트 AGENTS.md를 따른다.

- 버전을 바꿀 때 `pubspec.yaml`의 `version:`, `ios/Runner/Info.plist`의 `CFBundleShortVersionString`, `ios/Runner.xcodeproj/project.pbxproj`의 `MARKETING_VERSION`·`CURRENT_PROJECT_VERSION`을 함께 수정한다. 빌드본에서 이미 사용한 번호보다 높게.
- 작업 체크아웃은 `mobile/`, 대표 빌드 체크아웃은 별도다. 빌드 번호가 중복되지 않게 확인한다.
- **스토어 빌드는 대표가 직접 돌린다(12-01)** — AI는 코드·버전까지 준비하고 빌드하지 않는다. 빌드는 워크스페이스 `scripts/build_app.sh android|ios`로 한다(11-29). AppsFlyer 열쇠를 서버에서 받아 `--dart-define`으로 넣고, 빌드 결과에 들어갔는지 확인까지 한다. Android Studio·Xcode에서 바로 빌드하면 열쇠가 빠져 AppsFlyer가 꺼진다(2.3.13이 그렇게 나갔다).
- UI 작업은 루트 `DESIGN.md`를 먼저 읽는다. 새 코드는 `AppColors`·`AppTextStyles`·`AppRadius`·`AppShadows` 토큰을 쓴다. 크기 조정은 `AppFontSize`. 목록 로딩 `AppSkeletonList`, 주요 버튼 `AppPressScale`, 공고 뱃지 `JobSignalBadge`를 쓴다. 제목은 검정 계열, 보조 텍스트는 회색 계열. 확인 모달은 기본적으로 바텀시트.
- 카카오맵 `registerMarkerStyles`, `addMarkerLayer`, `clearMarkers(layerId:)`, `addMarkers(layerId:)`는 iOS 네이티브 크래시 때문에 사용하지 않는다. 단일 레이어에서 `clearMarkers()` 다음 `addMarkers(markerOptions:[...])` 순서로 처리한다.
- `setPoiVisible` 실패는 별도 try-catch로 처리하고 계속 진행한다. `_mapReady`는 그 성공 여부와 독립적으로 설정한다.
- Flutter 화면은 Dart MCP와 iOS 시뮬레이터에서 위젯 트리·런타임 오류·RenderFlex 넘침·핫 리로드를 확인한다. 점검표는 `albailju-flutter-qa` 스킬.
