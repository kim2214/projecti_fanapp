// 홈 "내 최애" 섹션이 라이브 상태 변화에 다시 그려지는지 검증한다.
// (라이브 맵을 목록의 itemBuilder 안에서만 읽으면 Obx가 구독하지 못해, 방송이
//  시작돼도 LIVE 배지가 붙지 않았다.)

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:projecti_fan_app/controllers/favorites_controller.dart';
import 'package:projecti_fan_app/controllers/global_controller.dart';
import 'package:projecti_fan_app/model/group.dart';
import 'package:projecti_fan_app/model/live_check_model.dart';
import 'package:projecti_fan_app/widget/home/home_favorites_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('최애 멤버가 방송을 시작하면 LIVE 배지가 붙고, 끝나면 사라진다', (tester) async {
    SharedPreferences.setMockInitialValues({
      'favorite_members': ['honeyz:ohwayo'],
    });
    final global = Get.put(GlobalController());
    Get.put(FavoritesController());

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HomeFavoritesSection(
            group: Group.honeyz,
            themeColor: Colors.pink,
            themeColorDark: Colors.red,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('내 최애'), findsOneWidget);
    expect(find.text('LIVE'), findsNothing);

    global.liveStatusOf(Group.honeyz)['ohwayo'] = LiveCheckModel(
      status: 'OPEN',
    );
    await tester.pump();
    expect(find.text('LIVE'), findsOneWidget);

    global.liveStatusOf(Group.honeyz)['ohwayo'] = LiveCheckModel(
      status: 'CLOSE',
    );
    await tester.pump();
    expect(find.text('LIVE'), findsNothing);

    // 컨트롤러의 2분 폴링 타이머를 끝낸다 — 남아 있으면 테스트가 실패로 처리된다.
    await Get.delete<FavoritesController>(force: true);
    await Get.delete<GlobalController>(force: true);
  });
}
