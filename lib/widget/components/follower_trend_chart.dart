import 'package:flutter/material.dart';
import 'package:projecti_fan_app/model/follower_point_model.dart';
import 'package:projecti_fan_app/theme/app_colors.dart';
import 'package:projecti_fan_app/utils/number_format.dart';

/// 치지직 팔로워 수 추이 (헤드라인 숫자 + 미니 선 그래프).
///
/// 팔로워는 누적값이라 하루 변화가 전체의 1% 미만이다 — 0 기준 막대로 그리면
/// 전부 같은 높이로 보이므로, 구간의 최소~최대만 담는 선 그래프를 쓴다(선은
/// 축을 잘라도 된다). 단일 지표라 범례는 없고, 값 라벨은 헤드라인(최신값)과
/// 구간 증감만, 날짜는 양 끝만 표시한다. 점이 하나뿐이면 숫자만 보인다.
class FollowerTrendChart extends StatelessWidget {
  /// 최신순 기록 (컨트롤러 조회 결과 그대로).
  final List<FollowerPointModel> history;
  final Color color;
  final Color colorDark;

  const FollowerTrendChart({
    super.key,
    required this.history,
    required this.color,
    required this.colorDark,
  });

  /// 오래된 → 최신 순으로 정렬한 점 목록. (순수 — 테스트 대상)
  static List<FollowerPointModel> pointsOf(List<FollowerPointModel> history) =>
      history.reversed.toList();

  /// 구간 증감 라벨: "최근 30일 +1,234" / "최근 7일 -12" / 변동 없음 "최근 7일 ±0".
  /// 마지막 기록이 이틀 이상 지났으면(서버 기록 중단) "최근"이 거짓이 되므로
  /// 구간 날짜로 쓴다: "8/16–9/14 +1,234". 점이 2개 미만이면 빈 문자열.
  /// [now]는 테스트용 주입. (순수 — 테스트 대상)
  static String deltaLabel(List<FollowerPointModel> points, {DateTime? now}) {
    if (points.length < 2) return '';
    final first = points.first;
    final last = points.last;
    final delta = last.followerCount - first.followerCount;
    final sign = delta > 0 ? '+' : (delta < 0 ? '-' : '±');
    final value = '$sign${formatCount(delta.abs())}';
    final today = now ?? DateTime.now();
    final lastAge = DateTime(
      today.year,
      today.month,
      today.day,
    ).difference(last.date);
    if (lastAge.inDays >= 2) {
      return '${first.dateLabel}–${last.dateLabel} $value';
    }
    final days = last.date.difference(first.date).inDays;
    return '최근 $days일 $value';
  }

  /// 각 점의 가로 위치(0~1)를 날짜에 비례해 정한다 — 순서대로 등간격이면 기록이
  /// 끊긴 구간(서버 중단)이 하루처럼 그려져 급등/급락으로 보인다. 모든 점이 같은
  /// 날이면 등간격으로 폴백. (순수 — 테스트 대상)
  static List<double> xPositionsOf(List<FollowerPointModel> points) {
    if (points.length < 2) return [for (final _ in points) 0.0];
    final start = points.first.date;
    final span = points.last.date.difference(start).inHours;
    if (span <= 0) {
      return [for (var i = 0; i < points.length; i++) i / (points.length - 1)];
    }
    return [for (final p in points) p.date.difference(start).inHours / span];
  }

  static const double _plotHeight = 56;

  @override
  Widget build(BuildContext context) {
    final points = pointsOf(history);
    if (points.isEmpty) return const SizedBox.shrink();

    final latest = formatCount(points.last.followerCount);
    final delta = deltaLabel(points);

    return Semantics(
      label: '치지직 팔로워 $latest명${delta.isEmpty ? '' : ', $delta'}',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 한 줄에 다 들어가면 양 끝에 두고, 큰 글꼴이면 증감 문구를 다음 줄로
            // 내린다 — 남는 폭에 말줄임하면 "최근 29…"처럼 증감이 가려졌다.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 8,
                runSpacing: 2,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '팔로워',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: context.textSub,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          '$latest명',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: context.textMain,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (delta.isNotEmpty)
                    Text(
                      delta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: context.textFaint),
                    ),
                ],
              ),
            ),
            if (points.length >= 2) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: _plotHeight,
                width: double.infinity,
                child: CustomPaint(
                  painter: _LinePainter(
                    values: [for (final p in points) p.followerCount],
                    xs: xPositionsOf(points),
                    line: colorDark,
                    fill: color.withAlpha(50),
                    ring: context.surface,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    points.first.dateLabel,
                    style: TextStyle(fontSize: 10, color: context.textFaint),
                  ),
                  Text(
                    points.last.dateLabel,
                    style: TextStyle(fontSize: 10, color: context.textFaint),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 2px 선 + 연한 면 + 끝점 마커(8px, 표면색 2px 링). y 범위는 값의 최소~최대에
/// 위아래 여백을 더한 것 — 모든 값이 같으면 가운데 수평선.
class _LinePainter extends CustomPainter {
  final List<int> values;

  /// 각 점의 가로 위치(0~1, [FollowerTrendChart.xPositionsOf]).
  final List<double> xs;
  final Color line;
  final Color fill;
  final Color ring;

  const _LinePainter({
    required this.values,
    required this.xs,
    required this.line,
    required this.fill,
    required this.ring,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    const pad = 6.0; // 끝점 마커 반지름 + 링이 잘리지 않을 여백
    final minV = values.reduce((a, b) => a < b ? a : b);
    final maxV = values.reduce((a, b) => a > b ? a : b);
    final range = (maxV - minV) == 0 ? 1 : (maxV - minV);

    Offset at(int i) {
      final x = pad + (size.width - pad * 2) * xs[i];
      final t = (values[i] - minV) / range;
      final y = pad + (size.height - pad * 2) * (1 - t);
      return Offset(x, y);
    }

    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (int i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }

    final area = Path.from(path)
      ..lineTo(at(values.length - 1).dx, size.height)
      ..lineTo(at(0).dx, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = fill);

    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    final end = at(values.length - 1);
    canvas.drawCircle(end, 6, Paint()..color = ring);
    canvas.drawCircle(end, 4, Paint()..color = line);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.values != values ||
      old.xs != xs ||
      old.line != line ||
      old.fill != fill;
}
