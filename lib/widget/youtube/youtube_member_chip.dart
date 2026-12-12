import 'package:flutter/material.dart';
import 'package:projecti_fan_app/model/member.dart';
import 'package:projecti_fan_app/theme/app_colors.dart';
import 'package:projecti_fan_app/widget/components/tap_semantics.dart';
import 'package:projecti_fan_app/widget/youtube_theme.dart';

/// YouTube 탭의 멤버 선택 칩 (프로필 사진 + 이름).
class YouTubeMemberChip extends StatelessWidget {
  final Member member;
  final bool isSelected;
  final VoidCallback onTap;

  const YouTubeMemberChip({
    super.key,
    required this.member,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: TapSemantics(
          selected: isSelected,
          child: GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: isSelected ? YouTubeTheme.red : context.surface,
                borderRadius: BorderRadius.circular(25),
                border: Border.all(
                  color: isSelected
                      ? YouTubeTheme.red
                      : YouTubeTheme.red.withAlpha(50),
                  width: 1.5,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: YouTubeTheme.red.withAlpha(60),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : [],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundImage: AssetImage(member.profileAssetPath),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    member.name,
                    style: TextStyle(
                      color: isSelected ? Colors.white : context.textMain,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          )),
    );
  }
}
