import 'package:flutter/material.dart';
import 'package:projecti_fan_app/model/group.dart';
import 'package:projecti_fan_app/model/member.dart';
import 'package:projecti_fan_app/theme/app_colors.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:projecti_fan_app/controllers/favorites_controller.dart';
import 'package:projecti_fan_app/model/streamer_model.dart';
import 'package:projecti_fan_app/model/live_check_model.dart';
import 'package:projecti_fan_app/widget/components/tap_semantics.dart';

class StreamerCard extends StatelessWidget {
  final StreamerModel streamer;
  final LiveCheckModel status;
  final String assetName;
  final String memberName;
  final Color themeColor;
  final Color themeColorDark;
  final Group group;

  /// 졸업 멤버 카드 — 사진을 흑백으로 깔고 "졸업" 배지를 붙인다. 최애 버튼·
  /// LIVE·생일 배지는 그리지 않는다.
  final bool graduated;

  const StreamerCard({
    super.key,
    required this.streamer,
    required this.status,
    required this.assetName,
    required this.memberName,
    required this.themeColor,
    required this.themeColorDark,
    required this.group,
    this.graduated = false,
  });

  @override
  Widget build(BuildContext context) {
    // 최애 버튼은 카드의 병합 시맨틱(TapSemantics) 밖 형제로 둔다 — 안에 두면
    // 카드 노드에 합쳐져 스크린리더가 버튼에 따로 초점을 줄 수 없다.
    if (graduated) return _buildCard(context);
    return Stack(
      children: [
        _buildCard(context),
        // 최애(즐겨찾기) 토글 버튼
        Positioned(top: 0, right: 0, child: _buildFavoriteButton()),
      ],
    );
  }

  Widget _buildCard(BuildContext context) {
    final isLive = !graduated && status.status == 'OPEN';
    final birthdayDays = streamer.daysUntilBirthday;
    final showBirthday =
        !graduated && birthdayDays != null && birthdayDays <= 7;

    return TapSemantics(
      child: GestureDetector(
        onTap: () {
          context.push('/streamerDetail?group=${group.id}&key=$assetName');
        },
        child: Container(
          decoration: BoxDecoration(
            color: context.surface,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: isLive
                    ? AppColors.live.withAlpha(40)
                    : themeColor.withAlpha(25),
                blurRadius: 15,
                offset: const Offset(0, 6),
              ),
            ],
            border: isLive
                ? Border.all(color: AppColors.live, width: 2.5)
                : null,
          ),
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 프로필 이미지
                  Expanded(
                    flex: 3,
                    child: ClipRRect(
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(20),
                        topRight: Radius.circular(20),
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              themeColor.withAlpha(30),
                              themeColor.withAlpha(60),
                            ],
                          ),
                        ),
                        // 방송 제목 띠는 사진 영역 안 아래쪽에 붙인다 — 카드 바닥 기준
                        // 고정 위치로 띄우면 글꼴을 키웠을 때 이름을 덮는다.
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.asset(
                              Member.profileAssetPathOf(group, assetName),
                              fit: BoxFit.cover,
                              // 졸업 멤버는 흑백으로 가라앉힌다.
                              color: graduated ? Colors.grey : null,
                              colorBlendMode: graduated
                                  ? BlendMode.saturation
                                  : null,
                            ),
                            if (isLive &&
                                status.liveTitle != null &&
                                status.liveTitle!.isNotEmpty)
                              Positioned(
                                left: 8,
                                right: 8,
                                bottom: 8,
                                child: _buildLiveTitle(status.liveTitle!),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // 이름 및 정보
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: context.surface,
                      borderRadius: const BorderRadius.only(
                        bottomLeft: Radius.circular(20),
                        bottomRight: Radius.circular(20),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          memberName,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: context.textMain,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        // LIVE 배지는 이름 줄이 아니라 그룹 줄에 둔다 — 이름과 같은 줄이면
                        // 글꼴을 키웠을 때 이름이 잘린다.
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                group.label,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: themeColorDark,
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (graduated)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: context.surfaceAlt,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '졸업',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: context.textSub,
                                  ),
                                ),
                              ),
                            if (isLive)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.live,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.circle,
                                      size: 6,
                                      color: Colors.white,
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      'LIVE',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              // 생일 임박 배지 (7일 이내)
              if (showBirthday)
                Positioned(
                  top: 8,
                  left: 8,
                  child: _buildBirthdayBadge(birthdayDays),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 라이브 중일 때 사진 아래쪽에 겹쳐 보여 주는 방송 제목 띠.
  Widget _buildLiveTitle(String title) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withAlpha(180),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 10,
          color: Colors.white,
          fontWeight: FontWeight.w500,
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _buildFavoriteButton() {
    final favorites = Get.find<FavoritesController>();

    // 라벨·아이콘 모두 Obx 안에서 읽어야 토글 즉시 갱신된다 (부모는 최애를 구독하지 않음).
    return Obx(() {
      final isFav = favorites.isFavorite(group, assetName);
      return TapSemantics(
        label: isFav ? '최애 해제' : '최애 지정',
        selected: isFav,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => favorites.toggle(group, assetName),
          // 보이는 원은 32dp, 투명 패딩으로 터치 영역을 48dp로 넓힌다.
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withAlpha(220),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(25),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(
                isFav ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 20,
                color: isFav ? AppColors.favorite : Colors.grey[400],
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _buildBirthdayBadge(int days) {
    final isToday = days == 0;
    const amber = AppColors.birthday;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: amber,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(25),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cake_rounded, size: 12, color: AppColors.onBirthday),
          const SizedBox(width: 4),
          Text(
            isToday ? '오늘' : 'D-$days',
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: AppColors.onBirthday,
            ),
          ),
        ],
      ),
    );
  }
}
