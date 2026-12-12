import 'package:flutter/material.dart';
import 'package:projecti_fan_app/theme/app_colors.dart';
import 'package:projecti_fan_app/widget/youtube_theme.dart';

/// 영상 목록 조회 실패 안내 — 다시 시도와 (가능하면) YouTube 채널로 가는 버튼.
class YouTubeErrorBody extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  /// 채널 페이지 열기. 채널 URL을 모르면 null — 버튼을 숨긴다.
  final VoidCallback? onOpenChannel;

  const YouTubeErrorBody({
    super.key,
    required this.message,
    required this.onRetry,
    this.onOpenChannel,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                color: context.surfaceAlt,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.error_outline_rounded,
                size: 50,
                color: context.textSub.withAlpha(100),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              '영상을 불러오지 못했어요',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: context.textMain,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: context.textSub,
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('다시 시도'),
              style: ElevatedButton.styleFrom(
                backgroundColor: YouTubeTheme.red,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
              ),
            ),
            // 피드 장애(유튜브 쪽 404/500)는 다시 시도해도 한동안 안 풀린다 —
            // 채널 페이지는 열리므로 영상은 거기서 볼 수 있게 한다.
            if (onOpenChannel != null) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: onOpenChannel,
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('YouTube에서 보기'),
                style: TextButton.styleFrom(
                  foregroundColor: context.textSub,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
