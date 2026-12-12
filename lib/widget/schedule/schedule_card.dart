import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:projecti_fan_app/theme/app_colors.dart';
import 'package:projecti_fan_app/utils/date_label.dart';
import 'package:projecti_fan_app/widget/components/status_message.dart';
import 'package:projecti_fan_app/widget/components/tap_semantics.dart';

/// 스케줄 탭의 멤버별 주간 스케줄 카드 (이름 헤더 + 스케줄 이미지).
class ScheduleCard extends StatelessWidget {
  final String imageURL;

  /// 스케줄 이미지 등록 시각 — 없으면(기록 전에 등록된 스케줄) 날짜 없이 표시한다.
  final DateTime? registeredAt;
  final String memberName;
  final Color themeColor;
  final Color themeColorDark;

  /// 흰 배경 위 글자·버튼용 톤 (다시 시도 버튼).
  final Color inkColor;

  const ScheduleCard({
    super.key,
    required this.imageURL,
    this.registeredAt,
    required this.memberName,
    required this.themeColor,
    required this.themeColorDark,
    required this.inkColor,
  });

  /// 카드 헤더의 상태 문구. 등록 시각이 있으면 "11/18 등록"처럼 날짜를 보여 줘
  /// 지난주 스케줄이 이번 주 것처럼 읽히지 않게 한다. [now]는 테스트용 주입.
  @visibleForTesting
  static String statusLabel(
      {required bool hasSchedule, DateTime? registeredAt, DateTime? now}) {
    if (!hasSchedule) return '스케줄 등록 전';
    if (registeredAt == null) return '스케줄 등록됨';
    return '${shortDateLabel(registeredAt, now: now)} 등록';
  }

  @override
  Widget build(BuildContext context) {
    final hasSchedule = imageURL.isNotEmpty;
    // 헤더 그라데이션(브랜드색) 위 글자색 — 라일락 위 흰 글자는 대비 1.5:1.
    final onHeader = AppColors.onBrand(themeColor);

    return TapSemantics(
        button: hasSchedule,
        child: GestureDetector(
          onTap: hasSchedule
              ? () {
                  // URL을 쿼리 파라미터에 끼워넣지 않는다 — 다운로드 URL의 '?'/'&'가
                  // 파싱을 깨뜨려 상세 화면에서만 이미지가 실패한다.
                  context.push('/scheduleDetail',
                      extra: (imageURL: imageURL, name: memberName));
                }
              : null,
          child: Container(
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: themeColor.withAlpha(25),
                  blurRadius: 15,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 멤버 이름 헤더
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        themeColor,
                        themeColorDark,
                      ],
                    ),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(20),
                      topRight: Radius.circular(20),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(50),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Center(
                          child: Text(
                            memberName.isNotEmpty ? memberName[0] : '?',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: onHeader,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              memberName,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: onHeader,
                              ),
                            ),
                            Text(
                              statusLabel(
                                  hasSchedule: hasSchedule,
                                  registeredAt: registeredAt),
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.onBrand(themeColor),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (hasSchedule)
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white.withAlpha(50),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.open_in_full_rounded,
                            size: 18,
                            color: onHeader,
                          ),
                        ),
                    ],
                  ),
                ),
                // 스케줄 이미지
                hasSchedule
                    ? ClipRRect(
                        borderRadius: const BorderRadius.only(
                          bottomLeft: Radius.circular(20),
                          bottomRight: Radius.circular(20),
                        ),
                        child: Container(
                          color: themeColor.withAlpha(10),
                          constraints: const BoxConstraints(
                            minHeight: 200,
                            maxHeight: 400,
                          ),
                          child: ExtendedImage.network(
                            imageURL,
                            fit: BoxFit.contain,
                            cache: true,
                            loadStateChanged: (ExtendedImageState state) {
                              switch (state.extendedImageLoadState) {
                                case LoadState.loading:
                                  return Container(
                                    height: 200,
                                    color: themeColor.withAlpha(15),
                                    child: Center(
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: themeColor,
                                      ),
                                    ),
                                  );
                                case LoadState.failed:
                                  // 상세 화면에 들어가지 않아도 여기서 다시 시도할 수 있게 한다.
                                  // 높이는 최소만 정한다 — 큰 글꼴에서 넘치지 않게.
                                  return Container(
                                    width: double.infinity,
                                    constraints:
                                        const BoxConstraints(minHeight: 200),
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                    color: themeColor.withAlpha(15),
                                    child: Column(
                                      // min: 바깥 최대 높이(400)까지 늘어나지 않게.
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        StatusMessage(
                                          compact: true,
                                          icon:
                                              Icons.image_not_supported_rounded,
                                          iconColor: themeColor.withAlpha(150),
                                          actionColor: inkColor,
                                          title: '이미지를 불러올 수 없습니다',
                                          onRetry: state.reLoadImage,
                                        ),
                                      ],
                                    ),
                                  );
                                case LoadState.completed:
                                  return null;
                              }
                            },
                          ),
                        ),
                      )
                    : Container(
                        height: 150,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: themeColor.withAlpha(15),
                          borderRadius: const BorderRadius.only(
                            bottomLeft: Radius.circular(20),
                            bottomRight: Radius.circular(20),
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.schedule_rounded,
                              size: 36,
                              color: themeColor.withAlpha(150),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '이번 주 스케줄이\n아직 등록되지 않았어요',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: context.textFaint,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '스케줄이 올라오면 여기에 표시됩니다',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11,
                                color: context.textFaint,
                              ),
                            ),
                          ],
                        ),
                      ),
              ],
            ),
          ),
        ));
  }
}
