import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:projecti_fan_app/model/group.dart';
import 'package:projecti_fan_app/theme/app_colors.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:projecti_fan_app/controllers/global_controller.dart';
import 'package:projecti_fan_app/utils/date_label.dart';
import 'package:projecti_fan_app/widget/components/tap_semantics.dart';
import 'package:projecti_fan_app/widget/components/status_message.dart';

class SchedulePageWidget extends StatefulWidget {
  const SchedulePageWidget({super.key});

  @override
  State<SchedulePageWidget> createState() => _SchedulePageWidgetState();
}

class _SchedulePageWidgetState extends State<SchedulePageWidget>
    with AutomaticKeepAliveClientMixin {
  @override
  Widget build(BuildContext context) {
    super.build(context);
    final globalController = Get.find<GlobalController>();

    return Obx(() {
      final group = globalController.currentGroup;
      final themeColor = AppColors.group(group);
      // 글자·아이콘용 톤 — acaxiaDark는 흰 배경 대비 1.8:1이라 쓰지 않는다(group_page와 동일).
      final themeColorDark = context.groupInk(group);
      final members = globalController.membersOf(group);
      // 카탈로그가 순서·구성의 단일 소스이고, URL은 같은 순서로 펼쳐져 온다.
      // 지연 빌더(SliverChildBuilderDelegate) 안에서 읽으면 Obx가 스케줄 갱신을
      // 감지하지 못하므로, 여기서 미리 읽어 의존성을 등록한다.
      final scheduleUrls = globalController.scheduleImageUrlsOf(group);
      // 키가 없으면 아직 요청 전(스플래시가 곧 시작한다) — 로딩으로 본다.
      final status =
          globalController.scheduleStatus[group] ?? LoadStatus.loading;
      // 스케줄이 하나라도 있으면 상태와 무관하게 목록을 보여준다 (새로고침 중 등).
      final hasAny = scheduleUrls.any((url) => url.isNotEmpty);

      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              themeColor.withAlpha(30),
              context.bg,
              themeColor.withAlpha(15),
            ],
            stops: const [0.0, 0.4, 1.0],
          ),
        ),
        child: RefreshIndicator(
          color: themeColorDark,
          onRefresh: () => _onRefresh(globalController, group),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // 헤더
              SliverToBoxAdapter(
                child: _buildHeader(
                    group, themeColor, themeColorDark, members.length),
              ),
              // 불러오는 중·실패는 "스케줄 등록 전" 카드 대신 상태를 그대로 알린다.
              if (!hasAny && status != LoadStatus.loaded)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: status == LoadStatus.failed
                      ? _buildLoadFailed(globalController, themeColorDark)
                      : Padding(
                          padding: const EdgeInsets.only(bottom: 100),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: themeColorDark,
                              strokeWidth: 2,
                            ),
                          ),
                        ),
                )
              else
                // 멤버 스케줄 리스트
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        // 스케줄 문서가 없는 멤버는 빈 URL → "스케줄 등록 전"으로 표시된다.
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: ScheduleCard(
                            imageURL: scheduleUrls[index],
                            registeredAt: globalController
                                .schedulesOf(group)[members[index].key]
                                ?.updatedAt,
                            memberName: members[index].name,
                            themeColor: themeColor,
                            themeColorDark: AppColors.groupDark(group),
                            inkColor: themeColorDark,
                          ),
                        );
                      },
                      childCount: members.length,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    });
  }

  /// 당겨서 새로고침 - 스케줄을 다시 불러옴
  Future<void> _onRefresh(
      GlobalController globalController, Group group) async {
    await globalController.loadScheduleFireStore(forceRefresh: true);
  }

  /// 스케줄 조회에 실패했고 보여줄 캐시도 없을 때 (오프라인 등).
  Widget _buildLoadFailed(GlobalController globalController, Color inkColor) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 100),
      child: Center(
        child: StatusMessage(
          icon: Icons.wifi_off_rounded,
          iconColor: inkColor.withAlpha(150),
          actionColor: inkColor,
          title: '스케줄을 불러오지 못했어요',
          subtitle: '네트워크 연결을 확인한 뒤 다시 시도해 주세요',
          onRetry: () =>
              globalController.loadScheduleFireStore(forceRefresh: true),
        ),
      ),
    );
  }

  Widget _buildHeader(
      Group group, Color themeColor, Color themeColorDark, int memberCount) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 그룹 정보
          Row(
            children: [
              // 로고
              Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: themeColor.withAlpha(60),
                      blurRadius: 15,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Image.asset(
                      group.logoAsset,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              // 텍스트 정보
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: themeColor.withAlpha(30),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'WEEKLY SCHEDULE',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.5,
                          color: themeColorDark,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      group.label,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: context.textMain,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          // 멤버 수 표시
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(12),
              boxShadow: AppColors.softShadow,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.people_alt_rounded,
                  size: 18,
                  color: themeColorDark,
                ),
                const SizedBox(width: 8),
                Text(
                  '멤버 $memberCount명',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.textMain,
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  width: 1,
                  height: 16,
                  color: context.divider,
                ),
                const SizedBox(width: 12),
                Icon(
                  Icons.calendar_today_rounded,
                  size: 16,
                  color: themeColorDark,
                ),
                const SizedBox(width: 8),
                Text(
                  '주간 스케줄',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: context.textSub,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}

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
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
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
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                color: themeColor.withAlpha(15),
                                child: Column(
                                  // min: 바깥 최대 높이(400)까지 늘어나지 않게.
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    StatusMessage(
                                      compact: true,
                                      icon: Icons.image_not_supported_rounded,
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
