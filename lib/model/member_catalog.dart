import 'package:projecti_fan_app/model/group.dart';
import 'package:projecti_fan_app/model/member.dart';

/// 멤버 정적 카탈로그 — 멤버 1명의 모든 메타데이터를 [Member] 객체 하나로 묶는다.
/// 키·순서·구성의 단일 소스이며, functions/index.js 의 MEMBER_CATALOG와 반드시
/// 동기화한다 (test/member_catalog_sync_test.dart가 검사, add-member skill 참고).
///
/// 졸업한 멤버는 지우지 않고 `graduated: true`로 남긴다 (양쪽 카탈로그 모두).
///
/// 컨트롤러와 분리돼 있어 GetX 인스턴스 없이 쓸 수 있다 — 알림 토픽 계산,
/// 백그라운드 isolate의 위젯 갱신 등.
abstract final class MemberCatalog {
  static const List<Member> honeyzMembers = [
    Member(
      key: 'honeychurros',
      name: '허니츄러스',
      group: Group.honeyz,
      chzzkBroadcastId: 'c0d9723cbb75dc223c6aa8a9d4f56002',
      youtubeChannelId: 'UCkQFRBUPh5mcF1kca4f_DvQ',
    ),
    Member(
      key: 'ayauke',
      name: '아야',
      group: Group.honeyz,
      chzzkBroadcastId: 'abe8aa82baf3d3ef54ad8468ee73e7fc',
      youtubeChannelId: 'UCZcjMonq-hln97npqkYdHjQ',
    ),
    Member(
      key: 'damyui',
      name: '담유이',
      group: Group.honeyz,
      chzzkBroadcastId: 'b82e8bc2505e37156b2d1140ba1fc05c',
      youtubeChannelId: 'UC_XRkKvydFB_wX1dlr7OHrg',
      graduated: true,
    ),
    Member(
      key: 'ddddragon',
      name: '디디디용',
      group: Group.honeyz,
      chzzkBroadcastId: '798e100206987b59805cfb75f927e965',
      youtubeChannelId: 'UCmNurVU0rTyYqU4W4N0Mbgg',
    ),
    Member(
      key: 'ohwayo',
      name: '오화요',
      group: Group.honeyz,
      chzzkBroadcastId: '65a53076fe1a39636082dd6dba8b8a4b',
      youtubeChannelId: 'UC1RdgfinRXTboGZLZ4xG5Aw',
    ),
  ];

  static const List<Member> acaxiaMembers = [
    Member(
      key: 'popopopo',
      name: '포포포포',
      group: Group.acaxia,
      chzzkBroadcastId: '3e3781d3bd20dadc2f6f6d5d30091195',
      youtubeChannelId: 'UCXE5gQZ5WIbtT6FJtG2g5ag',
    ),
    Member(
      key: 'violetaMone',
      name: '비올레타 모네',
      group: Group.acaxia,
      chzzkBroadcastId: '5c897b3e639045ca6e314bbaff991f73',
      youtubeChannelId: 'UC0dF0Yr7PVddxuIHp_xsFZg',
    ),
    Member(
      key: 'blaireRose',
      name: '블레어 로즈',
      group: Group.acaxia,
      chzzkBroadcastId: 'dae2de8eaa005a59163f2e4c045e1aa1',
      youtubeChannelId: 'UC4RqkMZg4xRy0gWizubvPLw',
    ),
    Member(
      key: 'hasiyo',
      name: '하시요',
      group: Group.acaxia,
      chzzkBroadcastId: 'b33c957eac9335d38e4043c3dca97675',
      youtubeChannelId: 'UCkmb3uZxHAx10m7QR8XJSpQ',
    ),
    Member(
      key: 'ryushiho',
      name: '류시호',
      group: Group.acaxia,
      chzzkBroadcastId: 'f36320c432d9f06095ce2cfbbf681c26',
      youtubeChannelId: 'UC-9fPSlVjMqG3zwbRT2XhXA',
    ),
  ];

  static const List<Member> lymsltMembers = [
    Member(
      key: 'ziyu',
      name: '지유',
      group: Group.lymslt,
      chzzkBroadcastId: 'd49ea46669f01de0bad6dbeb197c14fd',
      youtubeChannelId: 'UCoiobPII1RabqfDv41VxrJg',
    ),
    Member(
      key: 'chaerin',
      name: '채린',
      group: Group.lymslt,
      chzzkBroadcastId: '10c977b83435df8a3f216b4f81e6bf13',
      youtubeChannelId: 'UCzafnOGhtBvE8ZkZSLwGZ9A',
    ),
    Member(
      key: 'kaya',
      name: '카야',
      group: Group.lymslt,
      chzzkBroadcastId: 'ddcb26d75f28402d77bfc943c4aed575',
      youtubeChannelId: 'UCS9NBu_YZbODJoMR2n--Hnw',
    ),
    Member(
      key: 'youngyoung',
      name: '영영',
      group: Group.lymslt,
      chzzkBroadcastId: '933988403fe8a6b724920aee3e190dfe',
      youtubeChannelId: 'UCgwsiRyUBAteGNXEBanpoUw',
    ),
  ];

  /// 졸업 멤버까지 포함한 그룹별 전체 목록
  static List<Member> _everyoneOf(Group group) => switch (group) {
    Group.honeyz => honeyzMembers,
    Group.acaxia => acaxiaMembers,
    Group.lymslt => lymsltMembers,
  };

  static final Map<Group, List<Member>> _active = {
    for (final group in Group.values)
      group: List.unmodifiable(_everyoneOf(group).where((m) => !m.graduated)),
  };

  static final Map<Group, List<Member>> _graduated = {
    for (final group in Group.values)
      group: List.unmodifiable(_everyoneOf(group).where((m) => m.graduated)),
  };

  /// 그룹별 활동 멤버 목록. 졸업 멤버는 들어 있지 않다 — 라이브 폴링·스케줄·
  /// 생일·알림 토픽·위젯·YouTube 탭이 모두 이 목록을 쓰므로 자동으로 빠진다.
  static List<Member> of(Group group) => _active[group]!;

  /// 그룹별 졸업 멤버 목록 (멤버 탭의 "활동 종료 멤버"와 프로필 전용)
  static List<Member> graduatedOf(Group group) => _graduated[group]!;

  /// 모든 그룹의 활동 멤버 합본 (그룹 순서대로)
  static List<Member> get all => [
    for (final group in Group.values) ...of(group),
  ];
}
