import 'package:projecti_fan_app/model/group.dart';

/// 멤버의 정적 메타데이터를 한데 묶은 카탈로그 모델.
/// (이름/에셋/치지직 방송ID/유튜브 채널ID 등 — 여러 병렬 List를 대체)
///
/// Firestore에서 불러오는 동적 데이터(프로필/SNS URL)는 [StreamerModel]이 담당하며,
/// Member는 키/순서를 정의하는 단일 소스(catalog) 역할을 한다.
class Member {
  /// 문서 ID 겸 에셋 이름 (예: 'ohwayo')
  final String key;

  /// 표시 이름 (예: '오화요')
  final String name;

  /// 소속 그룹
  final Group group;

  /// 치지직 라이브 상태 폴링용 방송 ID
  final String chzzkBroadcastId;

  /// YouTube 채널 ID
  final String youtubeChannelId;

  /// 졸업(활동 종료)한 멤버. 멤버 탭의 "활동 종료 멤버"와 프로필에서만 보이고,
  /// 라이브·스케줄·생일·알림·위젯·YouTube 탭에서는 빠진다.
  final bool graduated;

  const Member({
    required this.key,
    required this.name,
    required this.group,
    required this.chzzkBroadcastId,
    required this.youtubeChannelId,
    this.graduated = false,
  });

  /// 에셋 이름 (현재는 key와 동일)
  String get assetName => key;

  /// 프로필 이미지 에셋 경로를 group/key로 만든다.
  /// (Member 인스턴스가 없어도 group·key만 있으면 만들 수 있게 static 제공 —
  ///  에셋 경로 규칙을 이 한 곳에 둔다.)
  static String profileAssetPathOf(Group group, String key) =>
      'assets/${group.id}/${key}_profile.webp';

  /// 프로필 이미지 에셋 경로 (예: 'assets/honeyz/ohwayo_profile.webp')
  String get profileAssetPath => profileAssetPathOf(group, key);

  /// 치지직 라이브 시청 페이지 URL을 broadcastId로 만든다.
  /// (앱 여러 곳·알림 payload에서 broadcastId만 들고 있어 static으로 제공 —
  ///  URL 형식이 바뀌면 이 한 곳만 고친다.)
  static String liveUrlOf(String broadcastId) =>
      'https://chzzk.naver.com/live/$broadcastId';

  /// 이 멤버의 치지직 라이브 시청 URL
  String get liveUrl => liveUrlOf(chzzkBroadcastId);

  /// 치지직 채널의 다시보기(VOD) 목록 URL을 broadcastId로 만든다.
  /// (broadcastId는 채널 ID와 같다. 세션별 VOD 매칭은 비공식 API가 필요해
  ///  하지 않고, 채널 다시보기 목록으로 보낸다 — 방금 끝난 방송이 맨 위에 온다.)
  static String replayUrlOf(String broadcastId) =>
      'https://chzzk.naver.com/$broadcastId/videos';
}
