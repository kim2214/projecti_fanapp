// ThemeController의 저장값 로드·모드 순환·영속화·아이콘 매핑 단위 테스트.
// 저장소는 SharedPreferences 목으로 대신한다(실패 경로는 삼키므로 결과값만 검증).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projecti_fan_app/controllers/theme_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<String?> _savedMode() async =>
    (await SharedPreferences.getInstance()).getString('theme_mode');

void main() {
  group('load (저장된 테마 선로딩)', () {
    test('저장값이 없으면 기본값 system', () async {
      SharedPreferences.setMockInitialValues({});
      final c = ThemeController();
      await c.load();
      expect(c.themeMode.value, ThemeMode.system);
    });

    test('light/dark/system 저장값을 각 모드로 복원', () async {
      for (final entry in const {
        'light': ThemeMode.light,
        'dark': ThemeMode.dark,
        'system': ThemeMode.system,
      }.entries) {
        SharedPreferences.setMockInitialValues({'theme_mode': entry.key});
        final c = ThemeController();
        await c.load();
        expect(c.themeMode.value, entry.value, reason: entry.key);
      }
    });

    test('알 수 없는 저장값은 system으로 처리', () async {
      SharedPreferences.setMockInitialValues({'theme_mode': 'solarized'});
      final c = ThemeController();
      await c.load();
      expect(c.themeMode.value, ThemeMode.system);
    });
  });

  group('cycle (system → light → dark → system 순환)', () {
    test('한 바퀴를 돌아 제자리로 온다', () async {
      SharedPreferences.setMockInitialValues({});
      final c = ThemeController();
      expect(c.themeMode.value, ThemeMode.system);

      await c.cycle();
      expect(c.themeMode.value, ThemeMode.light);
      await c.cycle();
      expect(c.themeMode.value, ThemeMode.dark);
      await c.cycle();
      expect(c.themeMode.value, ThemeMode.system);
    });

    test('바뀐 모드를 저장하고, 다음 load가 그 값을 복원한다', () async {
      SharedPreferences.setMockInitialValues({});
      final c = ThemeController();

      await c.cycle(); // system → light
      expect(await _savedMode(), 'light');

      final restored = ThemeController();
      await restored.load();
      expect(restored.themeMode.value, ThemeMode.light);
    });
  });

  group('icon (현재 모드 아이콘)', () {
    test('모드별 아이콘 매핑', () {
      final c = ThemeController();

      c.themeMode.value = ThemeMode.system;
      expect(c.icon, Icons.brightness_auto_rounded);
      c.themeMode.value = ThemeMode.light;
      expect(c.icon, Icons.light_mode_rounded);
      c.themeMode.value = ThemeMode.dark;
      expect(c.icon, Icons.dark_mode_rounded);
    });
  });
}
