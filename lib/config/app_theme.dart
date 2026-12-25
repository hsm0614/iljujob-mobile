// =========================================================
// 알바일주 디자인 시스템
// =========================================================
// 모든 색상/텍스트/그림자/간격은 여기서만 정의
// 화면에서는 AppColors.primary 등으로 참조

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// ─────────────────────────────────────────────────────────
// 색상 토큰
// ─────────────────────────────────────────────────────────
class AppColors {
  AppColors._();

  // ── Brand ──────────────────────────────────────────────
  static const primary      = Color(0xFF3B8AFF); // 브랜드 블루 (메인 액션)
  static const primaryDark  = Color(0xFF1D68E5); // 누르는 것(흰 글씨 버튼·글자 링크·선택) — 흰 글씨 대비 5:1
  static const primaryPressed = Color(0xFF1552BA); // 누르는 동안
  static const primaryLight = Color(0xFFEEF5FF); // 배경 틴트
  static const primaryMid   = Color(0xFFBDD9FF); // 포커스 링/구분선

  // ── Neutral ────────────────────────────────────────────
  static const bgPage    = Color(0xFFF2F4F6); // TDS grey100 // 페이지 배경 (카드 그림자 살리는 연회색)
  static const bgBase    = Color(0xFFF2F4F6); // bgPage 별칭
  static const bgCard    = Color(0xFFFFFFFF); // 카드/시트 배경
  static const bgMuted   = Color(0xFFF2F4F6); // TDS grey100 // 비활성 배경 (칩, 인풋)
  static const bgSoft    = Color(0xFFF7F8FA); // 흰 카드 안 숫자 칸 — bgMuted보다 한 단 옅게 (사장님 홈 시안, 2026-11)

  // ── Border ─────────────────────────────────────────────
  static const border    = Color(0xFFE5E8EB); // 일반 구분선
  static const borderSub = Color(0xFFF0F2F5); // 연한 구분선

  // ── Text ───────────────────────────────────────────────
  static const textPrimary   = Color(0xFF191F28); // 제목·강조
  static const textBody      = Color(0xFF4E5968); // TDS grey700 // 제목 아래 정보 줄(날짜·급여) — 제목보다 옅고 보조보다 진하게
  static const textSecondary = Color(0xFF6B7684); // TDS grey600 (흰 바탕 4.6:1) // 본문
  static const textTertiary  = Color(0xFF8B95A1); // TDS grey500 // 힌트·보조
  static const textDisabled  = Color(0xFFD1D6DB); // TDS grey300 // 비활성

  // ── Semantic ───────────────────────────────────────────
  static const error   = Color(0xFFDC2626);
  static const errorLight  = Color(0xFFFEF2F2); // 오류 연한 바탕
  static const errorBorder = Color(0xFFFECACA); // 오류 연한 테두리
  static const success = Color(0xFF10B981);
  static const warning = Color(0xFFF59E0B);
  static const warningDark = Color(0xFF92400E);
  static const warningText = Color(0xFF8C440C); // 시간이 급한 글(DESIGN.md) — 흰 바탕 7:1
  static const warningLight = Color(0xFFFFF7ED);
  static const warningBorder = Color(0xFFFED7AA);
  static const info    = Color(0xFF3B8AFF);

  // ── Badge 색상 ─────────────────────────────────────────
  // DESIGN.md Two-Signal: 뱃지 색은 주황(시간 급함)과 초록계열(돈·신뢰) 둘뿐이다.
  // 급여형(일급/주급/월급)은 모든 공고에 붙는 정보라 색을 주지 않는다 —
  // 파랑·인디고·하늘로 나눠 놨더니 서로 구분도 안 되고, 파랑은 "누를 수 있는 것"
  // 신호를 뺏어갔다. 급여형 뱃지는 중립(textSecondary)으로 그린다.
  static const badgeUrgent  = Color(0xFFEA8035); // 시간: 긴급·마감임박
  static const badgeSameDay = Color(0xFF059669); // 돈: 당일지급
  static const badgeSafe    = Color(0xFF4D7C0F); // 신뢰: 안심기업
  static const badgeNew     = Color(0xFFE55353); // 찜(하트) 전용 — 뱃지 아님

  // ── 제품·상태 색 ───────────────────────────────────────
  // 화면마다 하드코딩돼 있던 값을 여기로 올린다. 값은 그대로 두고
  // 관리 지점만 하나로 모은다 — 색 정책을 바꿀 때 여기 한 줄만 고치면 된다.
  /// 긴급호출(유료 상품) 색. 2026-10 빨강 그라데이션 → 주황 단색(시간 신호와 같은 값).
  /// 급함은 알리되 화면 전체가 경고처럼 보이지 않게.
  static const urgentCall = Color(0xFFEA8035);
  /// 진행 중·대기 상태(출근확정 proposed, 프로 플랜 등)
  static const pending = Color(0xFFFF9500);
  /// AI 기능 — 2026-10 보라 폐지. AI는 색이 아니라 기능 이름·아이콘으로 구분한다.
  static const aiAccent = textSecondary;

  // ── 구직자 활동등급 (CLAUDE.md 스펙) ───────────────────
  static const gradeS = Color(0xFFFF6B00); // 100점 이상
  static const gradeA = primary;           // 70~99
  static const gradeB = Color(0xFF22C55E); // 40~69
  static const gradeC = textTertiary;      // 20~39 · NEW
}

// ─────────────────────────────────────────────────────────
// 그림자 토큰
// ─────────────────────────────────────────────────────────
class AppShadows {
  AppShadows._();

  // 회색 바닥 위 흰 카드가 '살짝 떠 있다'는 것만 알리는 두 겹 (DESIGN.md card, 알파 합 0.07).
  // 넓게 퍼지는 그림자 + 바로 아래 접지 그림자 — 하나만 쓰면 뿌옇거나 선처럼 보인다.
  // 줄 목록(구직자 홈 공고 줄)엔 쓰지 않는다 — 흰 줄 + 구분선이 뼈대(급구)
  static const List<BoxShadow> card = [
    BoxShadow(color: Color(0x0A000000), blurRadius: 16, offset: Offset(0, 4)),
    BoxShadow(color: Color(0x08000000), blurRadius: 2, offset: Offset(0, 1)),
  ];

  static const List<BoxShadow> cardElevated = [
    BoxShadow(
      color: Color(0x14000000), // black 8%
      blurRadius: 20,
      offset: Offset(0, 4),
    ),
  ];

  // 파란 글로우는 '광고 앱' 인상을 만든다 — 버튼은 색만으로 충분하다
  static const List<BoxShadow> button = [];

  static const List<BoxShadow> bottomNav = [
    BoxShadow(
      color: Color(0x0A000000),
      blurRadius: 16,
      offset: Offset(0, -2),
    ),
  ];
}

// ─────────────────────────────────────────────────────────
// 라운드 반경 토큰
// ─────────────────────────────────────────────────────────
class AppRadius {
  AppRadius._();

  static const double xs  = 6;
  static const double sm  = 8;
  static const double md  = 12;
  static const double lg  = 16;
  static const double xl  = 20;
  static const double xxl = 24;
  static const double full = 999;
}

// ─────────────────────────────────────────────────────────
// 글자 크기 단계 (2026-10). 화면마다 숫자를 직접 쓰다 19·21·22·26pt가 섞였다 —
// 크기는 이 단계만 쓴다. 가능하면 AppTextStyles 를 먼저 쓰고, 굵기·색만 바꿀 때 이걸 쓴다.
// 11pt 하한(DESIGN.md) — 그보다 작은 단계는 없다.
// ─────────────────────────────────────────────────────────
class AppFontSize {
  AppFontSize._();
  static const double caption = 11;
  static const double meta = 12;
  static const double body2 = 13;
  static const double button = 14;
  static const double body1 = 15;
  static const double buttonLg = 16;
  static const double title = 17;
  static const double titleLg = 18;
  static const double h2 = 20;
  static const double h1 = 24;
  static const double display = 28;
  static const double hero = 46;
}

// ─────────────────────────────────────────────────────────
// 텍스트 스타일 토큰
// ─────────────────────────────────────────────────────────
/// 버튼·앱바 제목·칩·입력 힌트처럼 TextStyle을 통째로 바꿔 끼우는 곳은 ThemeData.fontFamily를
/// 물려받지 못해, 갤럭시에서 그 글자만 삼성 기본 글꼴로 나왔다(12-07 갤럭시). 그래서 스타일마다 글꼴을 박는다.
const _font = 'NotoSansKR';

class AppTextStyles {
  AppTextStyles._();

  /// 앱바 로고 — Jalnan2는 브랜드 순간 한정
  static const logo = TextStyle(
    fontFamily: 'Jalnan2TTF', fontSize: 20,
    color: AppColors.primary, height: 1.1,
  );

  /// 탭 화면 제목(내 활동·채팅·마이·캘린더·사장님 탭) — 홈 로고와 같은 잘난체로 통일 (2026-10 대표 요청)
  // 탭 화면 앱바 제목: 장난체 파랑 — 홈·내 활동·채팅·마이·달력·사장님 탭 공통 (대표 결정 2026-10-24,
  // DESIGN.md '제목 파랑 금지'의 예외는 탭 제목 한 곳)
  static const tabTitle = TextStyle(
    fontFamily: 'Jalnan2TTF', fontSize: 18,
    color: AppColors.primary, height: 1.1,
  );
  /// 화면 안 섹션 머리글('전체 공고' 등)
  static const sectionTitle = TextStyle(
    fontFamily: 'Jalnan2TTF', fontSize: 16,
    color: AppColors.textPrimary, height: 1.2,
  );

  // 제목
  static const h1 = TextStyle(fontFamily: _font, 
    fontSize: 24, fontWeight: FontWeight.w800,
    color: AppColors.textPrimary, height: 1.2, letterSpacing: -0.5,
  );
  static const h2 = TextStyle(fontFamily: _font, 
    fontSize: 20, fontWeight: FontWeight.w700,
    color: AppColors.textPrimary, height: 1.3, letterSpacing: -0.4,
  );
  static const h3 = TextStyle(fontFamily: _font, 
    fontSize: 17, fontWeight: FontWeight.w700,
    color: AppColors.textPrimary, height: 1.3, letterSpacing: -0.25,
  );

  // 본문
  static const body1 = TextStyle(fontFamily: _font, 
    fontSize: 15, fontWeight: FontWeight.w400,
    color: AppColors.textPrimary, height: 1.5,
  );
  static const body2 = TextStyle(fontFamily: _font, 
    fontSize: 13, fontWeight: FontWeight.w400,
    color: AppColors.textSecondary, height: 1.5,
  );

  // 캡션
  static const caption = TextStyle(fontFamily: _font, 
    fontSize: 11, fontWeight: FontWeight.w400,
    color: AppColors.textTertiary, height: 1.4,
  );
  static const captionBold = TextStyle(fontFamily: _font, 
    fontSize: 11, fontWeight: FontWeight.w600,
    color: AppColors.textTertiary, height: 1.4,
  );

  // 버튼
  static const btnLg = TextStyle(fontFamily: _font, 
    fontSize: 16, fontWeight: FontWeight.w700,
    color: Colors.white, height: 1.0,
  );
  static const btnMd = TextStyle(fontFamily: _font, 
    fontSize: 14, fontWeight: FontWeight.w600,
    height: 1.0,
  );
  static const btnSm = TextStyle(fontFamily: _font, 
    fontSize: 12, fontWeight: FontWeight.w600,
    height: 1.0,
  );

  // 공고 카드 전용
  static const jobTitle = TextStyle(fontFamily: _font, 
    fontSize: 15, fontWeight: FontWeight.w700,
    color: AppColors.textPrimary, height: 1.3,
  );
  static const jobPay = TextStyle(fontFamily: _font, 
    fontSize: 18, fontWeight: FontWeight.w800,
    color: AppColors.textPrimary, height: 1.1, letterSpacing: -0.4,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  /// 목록 급여 — 카드에서 가장 무거운 요소. 자릿수를 맞춰 위아래 금액이 정렬된다.
  static const jobPayHero = TextStyle(fontFamily: _font, 
    fontSize: 17, fontWeight: FontWeight.w800,
    color: AppColors.textPrimary, height: 1.1, letterSpacing: -0.4,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  /// 공고 상세 급여 — C안의 큰 숫자는 상세에서만 쓴다
  static const jobPayDisplay = TextStyle(fontFamily: _font, 
    fontSize: 24, fontWeight: FontWeight.w800,
    color: AppColors.textPrimary, height: 1.1, letterSpacing: -0.8,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const jobPayUnit = TextStyle(fontFamily: _font, 
    fontSize: 12, fontWeight: FontWeight.w700,
    color: AppColors.textSecondary,
  );
  static const jobPayType = TextStyle(fontFamily: _font, 
    fontSize: 12, fontWeight: FontWeight.w600,
    color: AppColors.primary,
  );
  // 회사명·거리·지원 N명은 지원 판단 정보 — 힌트 회색(#9CA3AF, 대비 2.5:1)이 아니라 본문 보조(4.8:1)
  static const jobMeta = TextStyle(fontFamily: _font, 
    fontSize: 12, fontWeight: FontWeight.w500,
    color: AppColors.textSecondary,
  );
  static const jobLocation = TextStyle(fontFamily: _font, 
    fontSize: 12, fontWeight: FontWeight.w500,
    color: AppColors.textTertiary,
  );
}

// ─────────────────────────────────────────────────────────
// 공통 위젯 스타일 헬퍼
// ─────────────────────────────────────────────────────────
class AppDecorations {
  AppDecorations._();

  static BoxDecoration card({
    double radius = AppRadius.lg,
    bool elevated = false,
  }) =>
      BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: elevated ? AppShadows.cardElevated : AppShadows.card,
      );

  static BoxDecoration inputField({bool focused = false}) => BoxDecoration(
        color: AppColors.bgMuted,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: focused ? AppColors.primary : AppColors.border,
          width: focused ? 1.5 : 1,
        ),
      );

  static BoxDecoration chip({bool selected = false}) => BoxDecoration(
        color: selected ? AppColors.primary : AppColors.bgMuted,
        borderRadius: BorderRadius.circular(AppRadius.full),
        border: Border.all(
          color: selected ? AppColors.primary : AppColors.border,
        ),
      );

  static BoxDecoration primaryButton() => BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(AppRadius.md),
        boxShadow: AppShadows.button,
      );
}

// ─────────────────────────────────────────────────────────
// ThemeData — MaterialApp에 적용
// ─────────────────────────────────────────────────────────
class AppTheme {
  AppTheme._();

  /// 상태 바·아래 내비게이션 바(갤럭시 세 버튼 줄). 앱바 기본값(SystemUiOverlayStyle.dark)은
  /// 내비 아이콘을 흰색으로 두어 안드로이드가 그 뒤에 검은 띠를 깔았다 — 앱 바닥이 잘려 보이던 원인(12-06 갤럭시).
  /// 투명 + 진한 아이콘이면 흰 하단 탭·고정 버튼 띠가 화면 끝까지 이어진다. 아이폰은 상태 바 값만 쓴다.
  static const systemUi = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );

  static final ButtonStyle _primaryButtonStyle = ElevatedButton.styleFrom(
    backgroundColor: AppColors.primaryDark,
    foregroundColor: Colors.white,
    // 비활성 = 회색 바탕 + 힌트 글씨(DESIGN.md). 연파랑은 '눌러도 되는 버튼'으로 읽혔다(11-15 대표 결정)
    disabledBackgroundColor: AppColors.bgMuted,
    disabledForegroundColor: AppColors.textTertiary,
    elevation: 0,
    shadowColor: Colors.transparent,
    minimumSize: const Size(64, 52),
    padding: const EdgeInsets.symmetric(horizontal: 20),
    textStyle: const TextStyle(fontFamily: _font, fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w600),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
  ).copyWith(
    // 누르는 동안 한 단계 진하게(DESIGN.md) — 검정 막을 덮는 대신 색을 바꾼다
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled)
        ? AppColors.bgMuted
        : s.contains(WidgetState.pressed)
        ? AppColors.primaryPressed
        : AppColors.primaryDark),
  );

  static ThemeData get theme => ThemeData(
        fontFamily: 'NotoSansKR', // 갤럭시·아이폰 같은 모양으로 (pubspec 주석 참고)
        // 누를 때: 안드로이드 물결 대신 살짝 어두워짐 (토스 press overlay · 당근도 물결 없음)
        splashFactory: NoSplash.splashFactory,
        splashColor: Colors.transparent,
        highlightColor: const Color(0x0F000000), // 검정 6%
        // 화면 전환: 안드로이드도 iOS처럼 오른쪽에서 밀려 들어온다 (기본은 확대·페이드라 플랫폼마다 달랐다)
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: CupertinoPageTransitionsBuilder(),
            TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          },
        ),
        useMaterial3: true,
        // 알바일주는 라이트 전용이다. 화면 색이 하드코딩으로 흩어져 있어
        // 다크 팔레트를 얹으면 절반만 뒤집힌 화면이 나온다.
        // brightness 를 명시해야 시스템 다크에서 키보드·시트 같은 네이티브
        // 요소까지 라이트로 따라온다. (다크 지원은 색 토큰화가 끝난 뒤)
        brightness: Brightness.light,
        // Jalnan2TTF는 브랜드명/타이틀에만 명시적으로 사용
        // 전역 적용 시 모든 텍스트가 볼드처럼 보이므로 시스템 폰트 사용
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          brightness: Brightness.light,
          primary: AppColors.primary,
          secondary: AppColors.primaryDark,
          surface: AppColors.bgCard,
          error: AppColors.error,
          onPrimary: Colors.white,
          onSurface: AppColors.textPrimary,
          // M3 기본은 팝업·날짜 고르기·드롭다운·다이얼로그 바탕을 파랑 섞인 연보라로 칠한다(안드로이드 기본 앱 느낌).
          // 우리 표면은 흰색 하나(12-06 갤럭시)
          surfaceTint: Colors.transparent,
          surfaceContainerLowest: AppColors.bgCard,
          surfaceContainerLow: AppColors.bgCard,
          surfaceContainer: AppColors.bgCard,
          surfaceContainerHigh: AppColors.bgCard,
        ),
        scaffoldBackgroundColor: AppColors.bgPage,
        // AppBar
        appBarTheme: const AppBarTheme(
          backgroundColor: AppColors.bgCard,
          foregroundColor: AppColors.textPrimary,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          toolbarHeight: 52,
          centerTitle: false,
          systemOverlayStyle: systemUi,
          titleTextStyle: TextStyle(fontFamily: _font, 
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
          // 뒤로가기·닫기는 잉크색 — 파랑은 화면 안의 주요 액션 몫
          iconTheme: IconThemeData(color: AppColors.textPrimary),
          actionsIconTheme: IconThemeData(color: AppColors.textPrimary),
        ),
        cardTheme: CardThemeData(
          color: AppColors.bgCard,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
        ),
        // ── 버튼 3종 (2026-10, 토스 TDS식) — 모양은 여기서만 정한다. 화면에서 styleFrom으로 다시 정하지 말 것
        //   주 버튼(Filled·Elevated): 파랑 채움 · 흰 글자 16/w600 · 높이 52 · 비활성은 연한 파랑(회색 아님)
        //   보조 버튼(Outlined): 회색 채움 · 검정 글자 · 테두리 없음
        //   글자 버튼(Text): 파란 글자
        filledButtonTheme: FilledButtonThemeData(style: _primaryButtonStyle),
        elevatedButtonTheme: ElevatedButtonThemeData(style: _primaryButtonStyle),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: AppColors.bgMuted,
            foregroundColor: AppColors.textPrimary,
            disabledForegroundColor: AppColors.textDisabled,
            side: BorderSide.none,
            elevation: 0,
            minimumSize: const Size(64, 48),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            textStyle: const TextStyle(fontFamily: _font, fontSize: AppFontSize.body1, fontWeight: FontWeight.w600),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: AppColors.primaryDark,
            textStyle: const TextStyle(fontFamily: _font, fontSize: AppFontSize.body1, fontWeight: FontWeight.w600),
          ),
        ),
        // InputDecoration
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColors.bgMuted,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          // 회색 채움 칸이 기본 — 테두리까지 그리면 회색 상자 안에 테두리 칸이 또 생겼다
          // (채팅 검색·입력창). 포커스일 때만 파란 테두리
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
          ),
          hintStyle: const TextStyle(fontFamily: _font, 
            color: AppColors.textTertiary,
            fontSize: 14,
            fontWeight: FontWeight.w400,
          ),
        ),
        // Chip
        chipTheme: ChipThemeData(
          backgroundColor: AppColors.bgMuted,
          selectedColor: AppColors.primaryLight,
          labelStyle: const TextStyle(fontFamily: _font, 
            fontSize: 12, fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
          side: const BorderSide(color: AppColors.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.full),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        ),
        // SnackBar
        // 토스식 토스트: 진회색 알약 + 흰 15 세미볼드, 화면 양옆 16 띄움
        snackBarTheme: SnackBarThemeData(
          backgroundColor: AppColors.textPrimary,
          contentTextStyle: const TextStyle(fontFamily: _font, 
            color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600, height: 1.4,
          ),
          actionTextColor: AppColors.primaryMid,
          behavior: SnackBarBehavior.floating,
          insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
        ),
        // BottomSheet
        // 스위치: 꺼짐도 테두리 없는 회색 트랙 + 흰 원 — 안드로이드 기본(진한 테두리·회색 원)이 켜짐과 따로 놀았다(11-15)
        switchTheme: SwitchThemeData(
          thumbColor: const WidgetStatePropertyAll(Colors.white),
          trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? AppColors.primary : AppColors.textDisabled,
          ),
          trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
          // M3는 꺼짐 원이 작다(16) — 투명 아이콘을 주면 켜짐과 같은 크기(24)로 그린다
          thumbIcon: const WidgetStatePropertyAll(Icon(Icons.circle, color: Colors.transparent)),
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: AppColors.bgCard,
          surfaceTintColor: Colors.transparent,
          modalBarrierColor: Color(0x4D000000),
          showDragHandle: false,
          elevation: 0,
          modalElevation: 0,
          clipBehavior: Clip.none,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        ),
        // Divider — dividerColor는 Material 부품(펼침 줄·표 등)이 따로 쓰는 값이라 같이 옅게
        dividerColor: AppColors.borderSub,
        // 펼침 줄: 펼치면 위아래에 진한 줄을 긋고 화살표·글자를 파랗게 바꾸는 게 기본이었다(12-06 갤럭시 지원자 카드)
        expansionTileTheme: const ExpansionTileThemeData(
          shape: Border(),
          collapsedShape: Border(),
          iconColor: AppColors.textTertiary,
          collapsedIconColor: AppColors.textTertiary,
          textColor: AppColors.textSecondary,
          collapsedTextColor: AppColors.textSecondary,
        ),
        dividerTheme: const DividerThemeData(
          color: AppColors.borderSub,
          thickness: 1,
          space: 0,
        ),
        // FloatingActionButton
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          elevation: 4,
          shape: CircleBorder(),
        ),
        // TextTheme (기본)
        textTheme: const TextTheme(
          displayLarge: AppTextStyles.h1,
          headlineMedium: AppTextStyles.h2,
          titleLarge: AppTextStyles.h3,
          bodyLarge: AppTextStyles.body1,
          bodyMedium: AppTextStyles.body2,
          labelSmall: AppTextStyles.caption,
        ),
      );
}
