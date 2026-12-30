import 'package:flutter/material.dart';
import 'package:projecti_fan_app/model/group.dart';
import 'package:projecti_fan_app/theme/app_colors.dart';
import 'package:get/get.dart';
import 'package:projecti_fan_app/controllers/global_controller.dart';
import 'package:projecti_fan_app/model/live_check_model.dart';
import 'package:projecti_fan_app/model/streamer_model.dart';
import 'package:projecti_fan_app/widget/components/streamer_card.dart';

class GroupPageWidget extends StatefulWidget {
  const GroupPageWidget({super.key});

  @override
  State<GroupPageWidget> createState() => _GroupPageWidgetState();
}

class _GroupPageWidgetState extends State<GroupPageWidget>
    with AutomaticKeepAliveClientMixin {
  final GlobalController _globalController = Get.find<GlobalController>();

  // 로딩 상태 관리 (Rx로 변경하여 Obx에서 감지)
  final RxBool _isLoading = true.obs;
  Group? _lastLoadedGroup;
  bool _isLoadingInProgress = false;

  @override
  void initState() {
    super.initState();

    // 초기 데이터 로드. 그룹 전환 시의 재로드는 항상 살아있는 홈 대시보드의
    // ever(selectedGroup)가 단일 소유한다 — 여기서도 ever를 걸면 같은
    // Firestore 조회·라이브 체크가 두 벌 나간다. 이 화면은 Obx로 캐시를
    // 구독하므로 홈이 채운 결과가 그대로 반영된다.
    _loadData();
  }

  @override
  void dispose() {
    _isLoading.close();
    super.dispose();
  }

  Future<void> _loadData() async {
    // 이미 로딩 중이면 스킵 (중복 호출 방지)
    if (_isLoadingInProgress) return;

    final currentGroup = _globalController.selectedGroup.value;

    // 이미 같은 그룹 데이터가 로드 완료되었으면 스킵
    if (_lastLoadedGroup == currentGroup && !_isLoading.value) {
      return;
    }

    _isLoadingInProgress = true;
    _isLoading.value = true;

    try {
      // 두 조회는 서로 독립적이라 병렬로 기다린다. 둘 다 실패를 내부에서
      // 흡수(캐시 유지·스낵바)하므로 예외를 던지지 않는다.
      await Future.wait([
        _globalController.loadStreamerFireStore(),
        _globalController.liveCheck(),
      ]);
      _lastLoadedGroup = currentGroup;
    } finally {
      _isLoadingInProgress = false;
      if (mounted) {
        _isLoading.value = false;
      }
    }
  }

  /// 당겨서 새로고침 - 멤버 정보와 라이브 상태를 다시 불러옴
  Future<void> _onRefresh() async {
    if (_isLoadingInProgress) return;
    _isLoadingInProgress = true;
    try {
      await Future.wait([
        _globalController.loadStreamerFireStore(forceRefresh: true),
        _globalController.refreshLiveStatus(),
      ]);
    } finally {
      _isLoadingInProgress = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return Obx(() {
      final group = _globalController.currentGroup;
      final themeColor = AppColors.group(group);
      // 글자(MEMBERS·카드 그룹명)·새로고침 표시에 쓰인다 — 아카시아는
      // acaxiaDark(흰 배경 대비 1.8:1) 대신 글자용 톤.
      final themeColorDark = context.groupInk(group);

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
        child: _buildBody(group, themeColor, themeColorDark),
      );
    });
  }

  Widget _buildBody(Group group, Color themeColor, Color themeColorDark) {
    final members = _globalController.streamersOf(group);

    // 첫 로딩(보여줄 데이터가 아직 없음)일 때만 스피너를 띄운다.
    // 조회에 실패해 members가 비어도 로딩이 끝나면 본문을 그린다 — 이름·프로필은
    // 정적 카탈로그에서 오고 Firestore 값은 기본값으로 대체되므로 화면이 성립하며,
    // 무엇보다 당겨서 새로고침(RefreshIndicator)에 도달할 수 있다.
    if (_isLoading.value && members.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(color: themeColorDark, strokeWidth: 3),
            const SizedBox(height: 16),
            Text(
              '멤버 정보를 불러오는 중...',
              style: TextStyle(
                fontSize: 14,
                color: context.textFaint,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    return _buildContent(group, themeColor, themeColorDark);
  }

  static const _memberGridDelegate = SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 2,
    mainAxisSpacing: 16,
    crossAxisSpacing: 16,
    childAspectRatio: 0.75,
  );

  Widget _buildContent(Group group, Color themeColor, Color themeColorDark) {
    // 카탈로그(membersOf)가 순서·구성의 단일 소스. 프로필/라이브 상태는 key로 조회.
    final catalog = _globalController.membersOf(group);
    final graduated = _globalController.graduatedMembersOf(group);
    final streamers = _globalController.streamersOf(group);
    final liveStatus = _globalController.liveStatusOf(group);

    // 데이터가 없는 멤버를 위한 기본값
    final defaultLiveStatus = LiveCheckModel(status: 'CLOSE', liveTitle: null);
    final defaultStreamer = StreamerModel.empty();

    return RefreshIndicator(
      color: themeColorDark,
      onRefresh: _onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // 헤더
          SliverToBoxAdapter(
            child: _buildHeader(
              group,
              themeColor,
              themeColorDark,
              catalog.length,
            ),
          ),
          // 멤버 그리드
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              graduated.isEmpty ? 100 : 0,
            ),
            sliver: SliverGrid(
              gridDelegate: _memberGridDelegate,
              delegate: SliverChildBuilderDelegate((context, index) {
                final member = catalog[index];
                return StreamerCard(
                  streamer: streamers[member.key] ?? defaultStreamer,
                  status: liveStatus[member.key] ?? defaultLiveStatus,
                  assetName: member.assetName,
                  memberName: member.name,
                  themeColor: themeColor,
                  themeColorDark: themeColorDark,
                  group: group,
                );
              }, childCount: catalog.length),
            ),
          ),
          // 활동 종료 멤버 (있을 때만) — 활동 멤버 아래에 따로 모아 보관한다.
          if (graduated.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 32, 24, 14),
                child: Row(
                  children: [
                    Icon(
                      Icons.bookmark_rounded,
                      size: 18,
                      color: context.textSub,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '활동 종료 멤버',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: context.textSub,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
              sliver: SliverGrid(
                gridDelegate: _memberGridDelegate,
                delegate: SliverChildBuilderDelegate((context, index) {
                  final member = graduated[index];
                  return StreamerCard(
                    streamer: streamers[member.key] ?? defaultStreamer,
                    status: defaultLiveStatus,
                    assetName: member.assetName,
                    memberName: member.name,
                    themeColor: themeColor,
                    themeColorDark: themeColorDark,
                    group: group,
                    graduated: true,
                  );
                }, childCount: graduated.length),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHeader(
    Group group,
    Color themeColor,
    Color themeColorDark,
    int memberCount,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
                    child: Image.asset(group.logoAsset, fit: BoxFit.contain),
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
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: themeColor.withAlpha(30),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'MEMBERS',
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
                Icon(Icons.people_alt_rounded, size: 18, color: themeColorDark),
                const SizedBox(width: 8),
                Text(
                  '멤버 $memberCount명',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.textMain,
                  ),
                ),
                const SizedBox(width: 12),
                Container(width: 1, height: 16, color: context.divider),
                const SizedBox(width: 12),
                Icon(Icons.touch_app_rounded, size: 16, color: themeColorDark),
                const SizedBox(width: 8),
                // 큰 글꼴에서는 화면 폭을 넘는다 — 안내 문구 쪽을 말줄임한다.
                Flexible(
                  child: Text(
                    '탭하여 상세 정보',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: context.textSub,
                    ),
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
