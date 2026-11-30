// 홈 라이브 카드 폭 계산 단위 테스트 (순수 계산 — 위젯 트리 없이 검증).

import 'package:flutter_test/flutter_test.dart';
import 'package:projecti_fan_app/widget/home/home_live_section.dart';

void main() {
  group('liveCardWidthFor', () {
    test('기본 글꼴이면 기본 폭 270', () {
      expect(HomeLiveSection.liveCardWidthFor(270, 411), 270);
    });

    test('글꼴을 키우면 넓어지되 화면 폭 - 56을 넘지 않는다', () {
      expect(HomeLiveSection.liveCardWidthFor(405, 411), 355);
      expect(HomeLiveSection.liveCardWidthFor(300, 411), 300);
    });

    test('화면 폭이 326보다 좁아도 예외 없이 기본 폭을 쓴다', () {
      // 상한(320 - 56 = 264)이 하한(270)보다 작아 clamp가 ArgumentError를 던지던 경우.
      expect(HomeLiveSection.liveCardWidthFor(270, 320), 270);
      expect(HomeLiveSection.liveCardWidthFor(432, 320), 270);
      expect(HomeLiveSection.liveCardWidthFor(270, 326), 270);
    });
  });
}
