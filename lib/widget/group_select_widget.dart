import 'dart:async';

import 'package:flutter/material.dart';
import 'package:projecti_fan_app/model/group.dart';
import 'package:projecti_fan_app/theme/app_colors.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:projecti_fan_app/controllers/global_controller.dart';
import 'package:projecti_fan_app/controllers/notification_controller.dart';
import 'package:projecti_fan_app/widget/components/tap_semantics.dart';

class GroupSelectWidget extends StatefulWidget {
  const GroupSelectWidget({super.key});

  @override
  State<GroupSelectWidget> createState() => _GroupSelectWidgetState();
}

class _GroupSelectWidgetState extends State<GroupSelectWidget> {
  final globalController = Get.find<GlobalController>();
  final _notificationController = Get.find<NotificationController>();

  /// 이 화면이 맨 위일 때(첫 실행·홈에서 ← 뒤) 알림을 탭하면 기본 화면이 없어
  /// 대기열만 쌓였다가, 사용자가 고른 그룹을 알림 그룹으로 덮어썼다.
  late final Worker _notificationTapWorker;

  @override
  void initState() {
    super.initState();
    _notificationTapWorker = ever(
      _notificationController.pendingTarget,
      (_) => _enterForNotification(),
    );
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _enterForNotification(),
    );
  }

  @override
  void dispose() {
    _notificationTapWorker.dispose();
    super.dispose();
  }

  /// 알림이 가리키는 그룹으로 바로 들어간다. 대기열은 그대로 두어 기본 화면이
  /// 스케줄 탭·프로필을 열게 한다. 기본 화면이 위에 있으면(이 화면이 맨 위가
  /// 아니면) 그쪽이 처리하므로 건드리지 않는다.
  void _enterForNotification() {
    final target = _notificationController.pendingTarget.value;
    if (target == null || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    unawaited(_selectGroup(target.group, fromNotification: true));
  }

  // 로딩 상태
  /// 처리 중인 그룹 (없으면 null)
  Group? _loadingGroup;

  Future<void> _selectGroup(
    Group group, {
    bool fromNotification = false,
  }) async {
    // 한 그룹을 처리하는 동안 다른 카드 탭도 무시한다 — 연타하면 두 호출이
    // 모두 끝까지 돌아 /baseScreen이 두 겹으로 push됐다.
    if (_loadingGroup != null) return;
    // 직접 고른 그룹이 우선 — 전에 탭했던 알림이 들어간 뒤 그룹을 바꾸지 않게 한다.
    if (!fromNotification) _notificationController.pendingTarget.value = null;
    setState(() => _loadingGroup = group);
    try {
      await globalController.selectGroup(group);

      // 스케줄을 미리 받아두되, 결과로 진입을 막지는 않는다. 멤버·라이브·영상은
      // 스케줄과 무관하게 동작하며, 조회에 실패하면 GlobalController가 안내
      // 스낵바를 띄운다. (예전엔 빈 결과면 아무 반응 없이 멈춰 오프라인에서
      //  앱에 아예 들어갈 수 없었다.)
      await globalController.loadScheduleFireStore();
      if (!mounted) return;
      unawaited(context.push('/baseScreen'));
    } finally {
      if (mounted) {
        setState(() => _loadingGroup = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppColors.honeyz.withAlpha(30),
              context.bg,
              AppColors.acaxia.withAlpha(30),
              AppColors.lymslt.withAlpha(30),
            ],
            stops: const [0.0, 0.4, 0.7, 1.0],
          ),
        ),
        child: SafeArea(
          // 멤버 데이터는 그룹 선택 뒤 각 화면이 불러온다 — 여기서 미리 받을
          // 필요가 없다 (첫 실행엔 그룹이 없어 어차피 빈 결과였다).
          child: _buildContent(),
        ),
      ),
    );
  }

  Widget _buildContent() {
    // 화면이 넉넉하면 카드가 남는 높이를 똑같이 나눠 갖고, 모자라면(작은 화면·
    // 큰 글꼴) 카드를 내용 크기로 두고 스크롤한다. 예전엔 카드가 화면 높이를
    // 무조건 나눠 가져, 그룹이 셋이 되자 작은 화면에서 글자가 읽기 어렵게 줄었다.
    return LayoutBuilder(
      builder: (context, constraints) {
        // 낮은 화면에서는 여백을 줄여 카드가 한 화면에 더 많이 보이게 한다.
        final compact = constraints.maxHeight < 700;
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 40),
            child: IntrinsicHeight(
              child: Column(
                children: [
                  SizedBox(height: compact ? 8 : 40),
                  // 헤더
                  _buildHeader(),
                  SizedBox(height: compact ? 20 : 50),
                  // 그룹 카드들
                  for (final group in Group.values) ...[
                    if (group != Group.values.first)
                      SizedBox(height: compact ? 12 : 20),
                    Expanded(child: _buildGroupCard(group: group)),
                  ],
                  SizedBox(height: compact ? 16 : 30),
                  // 하단 텍스트
                  Text(
                    '그룹을 선택하면 방송·스케줄·영상을 볼 수 있어요.',
                    style: TextStyle(
                      color: context.textFaint,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  SizedBox(height: compact ? 4 : 20),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader() {
    return Column(
      children: [
        // const Text(
        //   'SCHEDULE',
        //   style: TextStyle(
        //     fontSize: 14,
        //     fontWeight: FontWeight.w700,
        //     letterSpacing: 2,
        //     color: context.textMain,
        //   ),
        // ),
        // Container(
        //   padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        //   decoration: BoxDecoration(
        //     color: Colors.white,
        //     borderRadius: BorderRadius.circular(20),
        //     boxShadow: [
        //       BoxShadow(
        //         color: Colors.black.withAlpha(10),
        //         blurRadius: 10,
        //         offset: const Offset(0, 2),
        //       ),
        //     ],
        //   ),
        //   child: Row(
        //     mainAxisSize: MainAxisSize.min,
        //     children: [
        //       Icon(
        //         Icons.calendar_month_rounded,
        //         size: 20,
        //         color: AppColors.honeyz,
        //       ),
        //       const SizedBox(width: 8),
        //       const Text(
        //         'SCHEDULE',
        //         style: TextStyle(
        //           fontSize: 14,
        //           fontWeight: FontWeight.w700,
        //           letterSpacing: 2,
        //           color: context.textMain,
        //         ),
        //       ),
        //     ],
        //   ),
        // ),
        const SizedBox(height: 16),
        Text(
          '그룹 선택',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: context.textMain,
            letterSpacing: -0.5,
          ),
        ),
      ],
    );
  }

  Widget _buildGroupCard({required Group group}) {
    final name = group.label;
    final subtitle = group.labelEn;
    final color = AppColors.group(group);
    final logoAsset = group.logoAsset;
    final isLoading = _loadingGroup == group;
    // 라일락 위 흰 글자는 대비 1.5:1이라 거의 안 읽힌다.
    final foreground = AppColors.onBrand(color);
    return TapSemantics(
      child: GestureDetector(
        onTap: isLoading ? null : () => _selectGroup(group),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [color.withAlpha(200), color],
            ),
            boxShadow: [
              BoxShadow(
                color: color.withAlpha(80),
                blurRadius: 20,
                offset: const Offset(0, 10),
                spreadRadius: 0,
              ),
            ],
          ),
          // expand: 카드가 내용보다 커질 때(큰 글꼴) 내용을 위에 붙이지 않고
          // 세로 가운데에 둔다.
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 배경 패턴
              const Positioned(
                right: -30,
                bottom: -30,
                child: Opacity(
                  opacity: 0.15,
                  child: Icon(
                    Icons.music_note_rounded,
                    size: 180,
                    color: Colors.white,
                  ),
                ),
              ),
              // 컨텐츠
              Padding(
                padding: const EdgeInsets.all(24),
                child: Row(
                  children: [
                    // 로고
                    Container(
                      width: 100,
                      height: 100,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withAlpha(30),
                            blurRadius: 15,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Image.asset(logoAsset, fit: BoxFit.contain),
                        ),
                      ),
                    ),
                    const SizedBox(width: 20),
                    // 텍스트 정보 — 카드 폭을 넘으면(긴 이름·큰 글꼴) 넘치는 대신
                    // 통째로 줄여 그린다.
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              subtitle,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 2,
                                color: AppColors.onBrand(color),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              name,
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.bold,
                                color: foreground,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(height: 12),
                            // 들어가기 버튼 (누르면 그룹 홈으로 간다 — 예전 문구는 '스케줄 보기')
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withAlpha(50),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: Colors.white.withAlpha(100),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (isLoading)
                                    SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: foreground,
                                      ),
                                    )
                                  else
                                    Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 16,
                                      color: foreground,
                                    ),
                                  const SizedBox(width: 6),
                                  Text(
                                    isLoading ? '로딩 중...' : '들어가기',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: foreground,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
