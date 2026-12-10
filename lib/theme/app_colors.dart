import 'package:flutter/material.dart';
import 'package:projecti_fan_app/model/group.dart';

/// 앱 전역에서 쓰이는 커스텀 컬러 단일 정의.
/// (여러 위젯에 중복돼 있던 그룹 브랜드/시맨틱 컬러를 한 곳으로 통합)
class AppColors {
  AppColors._();

  // ── 그룹 브랜드 ──
  static const Color honeyz = Color(0xFFFF5E88);
  static const Color honeyzDark = Color(0xFFE84A75);
  /// 허니즈 브랜드색(분홍) 면 위의 글자 (분홍 대비 6:1, 진한 분홍 대비 4.7:1 —
  /// 흰 글자는 2.9:1). 아카시아의 [onAcaxia]와 같은 밝기의 아주 진한 톤.
  static const Color onHoneyz = Color(0xFF3D0019);

  /// 밝은 배경 위 허니즈 글자·아이콘 (흰 배경 대비 4.6:1 — honeyzDark는 3.7:1).
  static const Color honeyzTextLight = Color(0xFFD6336C);
  static const Color acaxia = Color(0xFFCCD1F9);
  static const Color acaxiaDark = Color(0xFFB8BEF0);

  /// 라일락(acaxia)은 텍스트로 쓰기엔 흐려서 별도 톤 사용 (다크 배경 대비 5.4:1)
  static const Color acaxiaText = Color(0xFF8A90D8);

  /// 밝은 배경 위 아카시아 글자·아이콘 (흰 배경 대비 5.5:1 — acaxiaText는 3:1).
  static const Color acaxiaTextLight = Color(0xFF5A60B8);

  /// 아카시아 브랜드색(라일락) 면 위의 글자 (대비 11:1 — 흰 글자는 1.5:1).
  /// 허니즈의 [onHoneyz]와 같은 밝기로 맞췄다 — 예전 #3D4380은 두 그룹을 나란히
  /// 놓으면 아카시아 쪽 글자만 옅어 보였다.
  static const Color onAcaxia = Color(0xFF15184A);

  // 라임솔트 — 공식 상징색을 확인하지 못해 그룹 이름(라임)에서 따온 임시 색이다.
  // 로고는 은색 글자뿐이라 색을 뽑을 수 없었다.
  static const Color lymslt = Color(0xFFC6F24E);
  static const Color lymsltDark = Color(0xFFB0DC3A);

  /// 라임색 면 위의 글자 (대비 13:1 — 흰 글자는 1.3:1).
  static const Color onLymslt = Color(0xFF1E2B00);

  /// 밝은 배경 위 라임솔트 글자·아이콘 (흰 배경 대비 5.1:1 — 라임색은 1.3:1).
  static const Color lymsltTextLight = Color(0xFF4F7A00);

  // ── 시맨틱 (라이트) ──
  // Project I 로고의 하늘색 — 알림 강조색(colors.xml notification_accent와 맞춘다)
  static const Color projectI = Color(0xFF31BDEF);
  static const Color textPrimary = Color(0xFF1A3A4A);
  static const Color live = Color(0xFFFF3B30);
  static const Color favorite = Color(0xFFFFB300);
  static const Color birthday = Color(0xFFFFA000);

  /// 생일 호박색을 채운 면 위의 글자·아이콘 (대비 6:1 — 흰 글자는 2:1).
  static const Color onBirthday = Color(0xFF4A2C00);

  /// 밝은 배경 위 생일 글자용 진한 호박색 (대비 5:1 — [birthday]는 2:1).
  static const Color birthdayTextLight = Color(0xFF9A5B00);

  // ── 시맨틱 (라이트 보조) ──
  static const Color lightTextSecondary = Color(0xFF757575); // grey[600]
  // 흐린 글자지만 방송 시간·링크·설명처럼 정보를 담는 곳이 많다. 예전 grey[500]
  // (#9E9E9E)은 흰 배경 대비 2.7:1이라 읽기 어려워 3.9:1로 올렸다.
  static const Color lightTextFaint = Color(0xFF808080);
  static const Color lightDivider = Color(0xFFE0E0E0); // grey[300]
  static const Color lightSurfaceAlt = Color(0xFFF2F2F4);

  // ── 다크 팔레트 ──
  static const Color darkBg = Color(0xFF14151A);
  static const Color darkSurface = Color(0xFF1F2128);
  static const Color darkSurfaceAlt = Color(0xFF262932);
  static const Color darkTextPrimary = Color(0xFFECEDEF);
  static const Color darkTextSecondary = Color(0xFFA8ACB3);
  static const Color darkTextFaint = Color(0xFF787C84);
  static const Color darkDivider = Color(0xFF33363F);

  // ── 그림자 ──
  /// 카드·둥근 버튼의 옅은 그림자 (여러 화면 공통).
  static const List<BoxShadow> softShadow = [
    BoxShadow(color: Color(0x08000000), blurRadius: 10, offset: Offset(0, 2)),
  ];

  // ── 그룹 헬퍼 (그룹 분기 반복 제거) ──
  static Color group(Group group) => switch (group) {
        Group.honeyz => honeyz,
        Group.acaxia => acaxia,
        Group.lymslt => lymslt,
      };
  static Color groupDark(Group group) => switch (group) {
        Group.honeyz => honeyzDark,
        Group.acaxia => acaxiaDark,
        Group.lymslt => lymsltDark,
      };

  /// 그룹 브랜드색 면 위의 글자색. 흰 글자는 분홍 위 2.9:1, 라일락 위 1.5:1,
  /// 라임 위 1.3:1이라 쓰지 않는다. 보조 글자도 이 색을 그대로 쓴다(크기·굵기로
  /// 구분) — 반투명으로 쓰면 배경과 섞여 대비가 3:1 안팎으로 떨어진다.
  static Color onGroup(Group group) => switch (group) {
        Group.honeyz => onHoneyz,
        Group.acaxia => onAcaxia,
        Group.lymslt => onLymslt,
      };

  /// [onGroup]의 색 버전 — 그룹 대신 브랜드색([group]·[groupDark])만 들고 있는
  /// 곳에서 쓴다. 색 값을 그룹 목록에서 찾으므로 브랜드색을 바꾸거나 그룹을
  /// 추가해도 여기를 따로 고칠 필요가 없다(예전엔 색을 하나씩 비교해, 빠뜨린
  /// 색이 조용히 허니즈 글자색으로 떨어졌다).
  static Color onBrand(Color brand) {
    for (final g in Group.values) {
      if (brand == group(g) || brand == groupDark(g)) return onGroup(g);
    }
    assert(false, '그룹 브랜드색이 아닌 색: $brand');
    return onHoneyz;
  }
}

/// 밝기(brightness)에 따라 전환되는 시맨틱 컬러.
/// 위젯에서 `context.surface`, `context.textMain` 처럼 사용한다.
extension AppColorsX on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  /// 페이지/스캐폴드 배경
  Color get bg => isDark ? AppColors.darkBg : Colors.white;

  /// 카드/컨테이너 표면
  Color get surface => isDark ? AppColors.darkSurface : Colors.white;

  /// 칩/인셋 등 보조 표면
  Color get surfaceAlt =>
      isDark ? AppColors.darkSurfaceAlt : AppColors.lightSurfaceAlt;

  /// 본문 주요 텍스트
  Color get textMain =>
      isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;

  /// 보조 텍스트 (기존 grey[600])
  Color get textSub =>
      isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

  /// 흐린 텍스트 (기존 grey[500]/[400])
  Color get textFaint =>
      isDark ? AppColors.darkTextFaint : AppColors.lightTextFaint;

  /// 아카시아 글자·아이콘색. 라일락 브랜드색은 밝은 배경에서 대비가 1.5~1.8:1
  /// 수준이라 글자로 쓰지 않는다 — 라이트는 진한 톤, 다크는 acaxiaText.
  Color get acaxiaInk =>
      isDark ? AppColors.acaxiaText : AppColors.acaxiaTextLight;

  /// 그룹색 글자·아이콘 톤 (흰 배경 위). 허니즈는 라이트에서 진한 분홍
  /// ([AppColors.honeyzTextLight]), 아카시아는 [acaxiaInk].
  Color groupInk(Group group) => switch (group) {
        Group.honeyz =>
          isDark ? AppColors.honeyzDark : AppColors.honeyzTextLight,
        Group.acaxia => acaxiaInk,
        Group.lymslt => lymsltInk,
      };

  /// 라임솔트 글자·아이콘색. 라임색은 밝은 배경에서 거의 안 보여 라이트는 진한
  /// 톤, 다크는 브랜드색을 쓴다.
  Color get lymsltInk =>
      isDark ? AppColors.lymsltDark : AppColors.lymsltTextLight;

  /// 켜진 스위치의 색. 브랜드색을 그대로 쓰되, 라일락처럼 옅은 브랜드색은
  /// 켜짐이 꺼짐처럼 흐리게 보여 글자용 진한 톤을 쓴다.
  Color groupSwitchColor(Group group) => switch (group) {
        Group.honeyz => AppColors.honeyz,
        Group.acaxia => acaxiaInk,
        Group.lymslt => lymsltInk,
      };

  /// 생일 글자·아이콘색 (연한 면 위). 라이트는 진한 톤, 다크는 호박색 그대로.
  Color get birthdayInk =>
      isDark ? AppColors.birthday : AppColors.birthdayTextLight;

  /// 구분선/연한 보더 (기존 grey[300])
  Color get divider => isDark ? AppColors.darkDivider : AppColors.lightDivider;
}
