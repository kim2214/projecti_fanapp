import 'package:flutter/material.dart';
import 'package:projecti_fan_app/model/group.dart';
import 'package:projecti_fan_app/theme/app_colors.dart';
import 'package:get/get.dart';
import 'package:projecti_fan_app/controllers/global_controller.dart';
import 'package:projecti_fan_app/widget/components/status_message.dart';
import 'package:projecti_fan_app/widget/schedule/schedule_card.dart';
import 'package:projecti_fan_app/widget/schedule/schedule_header.dart';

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
                child: ScheduleHeader(
                  group: group,
                  themeColor: themeColor,
                  themeColorDark: themeColorDark,
                  memberCount: members.length,
                ),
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

  @override
  bool get wantKeepAlive => true;
}

