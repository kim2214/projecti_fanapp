import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:projecti_fan_app/model/group.dart';
import 'package:projecti_fan_app/theme/app_colors.dart';

/// WCAG 대비 비율 (1:1 ~ 21:1).
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('그룹 브랜드색 면 위 글자색', () {
    // 브랜드색을 바꾸거나 그룹을 추가했을 때 글자가 안 읽히게 되는 것을 막는다.
    for (final g in Group.values) {
      test('${g.id}: 브랜드색·진한 브랜드색 위에서 대비 4.5:1 이상', () {
        final on = AppColors.onGroup(g);
        expect(contrast(on, AppColors.group(g)), greaterThanOrEqualTo(4.5));
        expect(contrast(on, AppColors.groupDark(g)), greaterThanOrEqualTo(4.5));
      });

      test('${g.id}: onBrand가 색으로도 같은 글자색을 찾는다', () {
        expect(AppColors.onBrand(AppColors.group(g)), AppColors.onGroup(g));
        expect(AppColors.onBrand(AppColors.groupDark(g)), AppColors.onGroup(g));
      });
    }

    test('그룹끼리 브랜드색이 겹치지 않는다 (겹치면 onBrand가 앞 그룹 것을 고른다)', () {
      final colors = [
        for (final g in Group.values) ...[
          AppColors.group(g),
          AppColors.groupDark(g),
        ],
      ];
      expect(colors.toSet().length, colors.length);
    });
  });
}
