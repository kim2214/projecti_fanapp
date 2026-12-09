import 'dart:async';
import 'dart:developer' as developer;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:projecti_fan_app/model/birthday_entry.dart';
import 'package:projecti_fan_app/model/live_check_model.dart';
import 'package:projecti_fan_app/model/live_member_entry.dart';
import 'package:projecti_fan_app/model/follower_point_model.dart';
import 'package:projecti_fan_app/model/group.dart';
import 'package:projecti_fan_app/model/live_session_model.dart';
import 'package:projecti_fan_app/utils/timed_cache.dart';
import 'package:projecti_fan_app/model/member.dart';
import 'package:projecti_fan_app/model/schedule_model.dart';
import 'package:projecti_fan_app/model/streamer_model.dart';
import 'package:projecti_fan_app/services/chzzk_service.dart';
import 'package:projecti_fan_app/services/live_widget_service.dart';
import 'package:projecti_fan_app/utils/app_snackbar.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 오프라인이라 서버에 닿지 못했고 로컬 캐시도 비어 있는 조회 결과.
/// "데이터 없음"과 구분해 캐시에 남기지 않고 다음 조회에서 재시도한다.
class OfflineEmptyResultException implements Exception {
  const OfflineEmptyResultException();

  @override
  String toString() => 'OfflineEmptyResultException';
}

/// 화면에 보여줄 데이터의 로드 상태 (캐시가 비었을 때의 의미를 구분한다).
enum LoadStatus { loading, loaded, failed }

class GlobalController extends GetxController {
  // 치지직 조회는 테스트에서 주입할 수 있도록 생성자로 받는다 (기본: 공유 인스턴스).
  GlobalController({ChzzkService? chzzk})
      : _chzzk = chzzk ?? ChzzkService.instance;

  final ChzzkService _chzzk;

  // 지연 초기화: 생성 시점에 Firebase에 접근하지 않으므로, 순수 로직(정렬/필터)
  // 테스트에서 Firebase 초기화 없이 컨트롤러를 만들 수 있다. 첫 Firestore 호출 시 init.
  late final FirebaseFirestore _fireStore = FirebaseFirestore.instance;

  // 라이브 상태 주기 갱신
  static const Duration _liveRefreshInterval = Duration(minutes: 2);

  // Firestore 조회가 네트워크 멈춤에 무한 대기하지 않도록 하는 타임아웃.
  // 2분 폴링과 겹쳐 쌓이지 않게 치지직 조회(ChzzkService)와 같은 8초를 쓴다.
  static const Duration _requestTimeout = ChzzkService.defaultTimeout;

  // 서버(Cloud Function pollLiveStatus)가 1분 주기로 10명 상태를 집계하는 문서.
  // 클라는 이 문서를 우선 읽어 치지직 직접 폴링(클라 수 × 멤버 수만큼의 요청)을 대체한다.
  static const String _liveStatusDocPath = 'live_status/current';

  // 집계 문서가 이보다 오래되면(서버 폴링 중단 의심) 치지직 직접 폴링으로 폴백한다.
  // 서버는 1분 주기라 정상이면 1분 미만이며, 몇 번 놓쳐도 견디도록 여유를 둔다.
  // 홈스크린 위젯(LiveWidgetService)도 같은 기준으로 stale을 판정한다.
  static const Duration serverStatusMaxAge = Duration(minutes: 5);

  /// 집계 문서가 이보다 오래 멈춰 있어야 "알림 발송 중단"으로 안내한다.
  /// 직접 폴링 폴백 기준([serverStatusMaxAge])은 기기 시계와 비교하므로, 시계가
  /// 몇 분 빠른 기기는 서버가 정상이어도 늘 오래된 것으로 본다 — 폴백은 해가
  /// 없지만 경고는 거짓이 되므로 여유를 크게 둔다.
  static const Duration pushDownMaxAge = Duration(minutes: 30);

  /// 멤버별 라이브 상태를 마지막으로 확인한 시각 (서버 집계 반영·직접 조회 성공).
  /// 직접 폴링에서 조회가 계속 실패한 멤버의 직전 값을 언제까지 믿을지 판단한다
  /// ([mergeDirectPoll]).
  final Map<String, DateTime> _liveObservedAt = {};
  Timer? _liveRefreshTimer;
  AppLifecycleListener? _lifecycleListener;

  @override
  void onInit() {
    super.onInit();

    // 포그라운드 상태에서 주기적으로 양쪽 그룹 라이브 상태 갱신 (통합 LIVE 화면 대응)
    _startLiveRefreshTimer();

    // 백그라운드에서는 폴링을 멈추고, 복귀하면 즉시 갱신 후 폴링 재개한다.
    // (백그라운드에서 2분 주기 폴링이 계속 돌면 배터리·네트워크만 낭비된다.)
    _lifecycleListener = AppLifecycleListener(
      onResume: _handleResume,
      onPause: _handlePause,
    );
  }

  @override
  void onClose() {
    _stopLiveRefreshTimer();
    _lifecycleListener?.dispose();
    super.onClose();
  }

  void _startLiveRefreshTimer() {
    _liveRefreshTimer?.cancel();
    _liveRefreshTimer = Timer.periodic(
      _liveRefreshInterval,
      (_) => refreshAllLiveStatus(),
    );
  }

  void _stopLiveRefreshTimer() {
    _liveRefreshTimer?.cancel();
    _liveRefreshTimer = null;
  }

  /// 포그라운드 복귀: 즉시 1회 갱신하고 주기 폴링을 재개한다.
  ///
  /// onResume은 inactive→resumed(알림창 내림, 권한·리뷰 다이얼로그 등)에도
  /// 불린다. 그때는 폴링이 계속 돌고 있으므로 갱신·타이머 리셋을 하지 않고,
  /// 실제로 pause돼 타이머가 멈췄던 경우에만 갱신한다.
  void _handleResume() {
    if (_liveRefreshTimer != null) return;
    refreshAllLiveStatus();
    // 앱을 최근 앱에 둔 채 며칠 뒤 열어도 지난 스케줄이 남지 않게 한다
    // (오래됐을 때만 다시 읽는다 — [scheduleMaxAge]).
    unawaited(loadScheduleFireStore());
    // 프로필(생일·SNS 링크)도 같은 이유로 — 다시 읽으면 생일 D-day도 새로 그려진다.
    unawaited(loadStreamerFireStore());
    _startLiveRefreshTimer();
  }

  /// 백그라운드 진입: 주기 폴링을 멈춰 자원 낭비를 막는다.
  void _handlePause() {
    _stopLiveRefreshTimer();
  }

  /// 선택된 그룹. 그룹 선택(첫 실행) 또는 복원 전에는 null.
  final Rxn<Group> selectedGroup = Rxn<Group>();

  /// 화면용 현재 그룹. 그룹을 쓰는 화면(기본 화면 이하)은 그룹 선택·복원 뒤에만
  /// 열리므로 null일 일이 없다 — 만약을 대비해 허니즈로 그린다. Obx 안에서
  /// 읽으면 [selectedGroup]을 구독한다. 데이터 로드는 null을 직접 검사한다.
  Group get currentGroup => selectedGroup.value ?? Group.honeyz;

  // 마지막 선택 그룹 영속화 키 — 다음 실행 스플래시에서 복원해 그룹 선택을 건너뛴다.
  static const String _groupPrefsKey = 'selected_group';

  /// 그룹 선택/전환 단일 진입점 — 값 반영과 기기 영속화를 함께 한다.
  /// 값을 먼저 반영하므로 저장이 실패해도 이번 실행 동작에는 영향이 없다
  /// (다음 실행에서 그룹 선택 화면이 다시 뜰 뿐이다).
  Future<void> selectGroup(Group group) async {
    selectedGroup.value = group;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_groupPrefsKey, group.id);
    } catch (_) {
      // 저장 실패는 무시.
    }
  }

  /// 저장된 마지막 선택 그룹을 복원한다. 유효한 그룹이면 [selectedGroup]에
  /// 반영하고 그 값을, 없거나(첫 실행) 유효하지 않으면(읽기 실패 포함) null을
  /// 반환해 호출부(스플래시)가 그룹 선택 화면으로 보내게 한다.
  Future<Group?> restoreSelectedGroup() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = Group.fromId(prefs.getString(_groupPrefsKey));
      if (saved == null) return null;
      selectedGroup.value = saved;
      return saved;
    } catch (_) {
      return null;
    }
  }

  // 스케줄도 멤버 데이터와 동일하게 member.key로 조회하는 Map으로 보관한다.
  // (리스트로 두면 문서가 없는 멤버가 빠지면서 카탈로그와 인덱스가 어긋나,
  //  소비 측에서 다른 멤버의 스케줄에 엉뚱한 이름이 붙는다.)
  final Map<Group, RxMap<String, ScheduleModel>> _schedules = {
    for (final group in Group.values) group: <String, ScheduleModel>{}.obs,
  };

  /// 그룹별 스케줄 로드 상태. 빈 캐시만으로는 "로딩 중·불러오기 실패·문서 없음
  /// (등록 전)"을 구분할 수 없어, 오프라인에서도 전원 "등록 전"으로 보였다.
  /// 키가 없으면 아직 요청 전(스플래시가 곧 시작한다) — 로딩 중으로 다룬다.
  final RxMap<Group, LoadStatus> scheduleStatus = <Group, LoadStatus>{}.obs;

  /// 스케줄 캐시를 다시 읽지 않고 믿는 시간. 앱 프로세스는 며칠씩 살아 있을 수
  /// 있어, 한 번 읽은 캐시를 끝까지 쓰면 지난 주 스케줄이 계속 보인다.
  static const Duration scheduleMaxAge = Duration(minutes: 10);

  /// 그룹별 스케줄을 서버에서 마지막으로 읽어 온 시각 (성공한 조회만).
  final Map<Group, DateTime> _scheduleLoadedAt = {};

  /// 마지막 조회([loadedAt])가 없거나 [scheduleMaxAge]보다 오래됐는지.
  /// (시계와 분리된 순수 판정 — 테스트 대상)
  @visibleForTesting
  static bool isScheduleStale(DateTime? loadedAt, DateTime now) =>
      loadedAt == null || now.difference(loadedAt) > scheduleMaxAge;

  /// 스케줄 푸시를 앱이 켜진 채 받았을 때: 그 그룹의 캐시를 오래된 것으로
  /// 표시하고, 지금 보고 있는 그룹이면 바로 다시 읽는다. 다른 그룹이면 그
  /// 그룹으로 전환할 때 다시 읽힌다.
  void onSchedulePushed(Group group) {
    _scheduleLoadedAt.remove(group);
    if (selectedGroup.value == group) unawaited(loadScheduleFireStore());
  }

  /// 멤버 프로필 캐시를 다시 읽지 않고 믿는 시간. 프로필(생일·SNS 링크)은 거의
  /// 바뀌지 않아 스케줄보다 길게 둔다 — 그래도 프로세스가 며칠 살아 있으면
  /// 당겨서 새로고침 전까지 옛 값이 남으므로 끝없이 믿지는 않는다.
  static const Duration streamerMaxAge = Duration(hours: 1);

  /// 그룹별 프로필을 서버에서 마지막으로 읽어 온 시각 (성공한 조회만).
  final Map<Group, DateTime> _streamersLoadedAt = {};

  /// 마지막 조회([loadedAt])가 없거나 [streamerMaxAge]보다 오래됐는지.
  /// (시계와 분리된 순수 판정 — 테스트 대상)
  @visibleForTesting
  static bool isStreamerStale(DateTime? loadedAt, DateTime now) =>
      loadedAt == null || now.difference(loadedAt) > streamerMaxAge;

  // 멤버 데이터/라이브 상태는 member.key로 조회하는 Map으로 보관한다.
  // (카탈로그와 인덱스로 페어링하지 않으므로, 멤버 추가·순서 변경에도 어긋나지 않는다.
  //  문서/조회 결과가 없는 멤버는 맵에 없을 뿐이며, 소비 측은 "없음 = 비방송"으로 다룬다.)
  final Map<Group, RxMap<String, StreamerModel>> _streamers = {
    for (final group in Group.values) group: <String, StreamerModel>{}.obs,
  };
  final Map<Group, RxMap<String, LiveCheckModel>> _liveStatus = {
    for (final group in Group.values) group: <String, LiveCheckModel>{}.obs,
  };

  /// 마지막 라이브 갱신에서 상태를 하나도 받지 못한 그룹 (서버 집계·직접 폴링
  /// 모두 실패 — 오프라인 등). 이때 캐시는 직전 값이거나(있으면) 전원 CLOSE라,
  /// 화면이 "방송 중인 멤버가 없어요"를 사실처럼 보여주지 않도록 참고한다.
  final RxSet<Group> liveUnavailableGroups = <Group>{}.obs;

  // 멤버별 마지막 방송 세션 요약 (서버 집계 문서의 lastSessions). 홈 "오늘
  // 방송했어요" 섹션용 — 서버가 종료 시 함께 써주므로 추가 읽기가 없다.
  RxMap<String, LiveSessionModel> lastSessions =
      <String, LiveSessionModel>{}.obs;

  /// 서버 폴링(`pollLiveStatus`)이 멈춘 것으로 관측됐는지.
  ///
  /// 집계 문서가 없거나 stale일 때만 true로 둔다 — 조회 실패·오프라인 캐시
  /// 응답은 서버 상태를 알 수 없으므로 건드리지 않고, 429 백오프로 쉬는 중이면
  /// ([isServerBackingOff]) 중단으로 보지 않는다.
  ///
  /// **추론**: 푸시를 보내는 함수들(라이브·스케줄·생일)은 폴링과 같은 Functions
  /// 배포에 있으므로, 폴링이 멈췄으면 푸시도 오지 않는다고 본다. 알림 설정
  /// 화면이 "켜면 알림이 온다"고 약속하지 않도록 이 값을 참고한다.
  /// (라이브 현황 자체는 치지직 직접 폴링으로 폴백하므로 영향이 없다.)
  final RxBool pushServiceDown = false.obs;

  // 멤버 정적 카탈로그 — 멤버 1명의 모든 메타데이터를 Member 객체 하나로 묶는다.
  // (기존 *Sequence/*NameList/*AssetName/*BrodcastIDList 병렬 리스트를 대체)
  static const List<Member> honeyzMembers = [
    Member(
        key: 'honeychurros',
        name: '허니츄러스',
        group: Group.honeyz,
        chzzkBroadcastId: 'c0d9723cbb75dc223c6aa8a9d4f56002',
        youtubeChannelId: 'UCkQFRBUPh5mcF1kca4f_DvQ'),
    Member(
        key: 'ayauke',
        name: '아야',
        group: Group.honeyz,
        chzzkBroadcastId: 'abe8aa82baf3d3ef54ad8468ee73e7fc',
        youtubeChannelId: 'UCZcjMonq-hln97npqkYdHjQ'),
    Member(
        key: 'damyui',
        name: '담유이',
        group: Group.honeyz,
        chzzkBroadcastId: 'b82e8bc2505e37156b2d1140ba1fc05c',
        youtubeChannelId: 'UC_XRkKvydFB_wX1dlr7OHrg'),
    Member(
        key: 'ddddragon',
        name: '디디디용',
        group: Group.honeyz,
        chzzkBroadcastId: '798e100206987b59805cfb75f927e965',
        youtubeChannelId: 'UCmNurVU0rTyYqU4W4N0Mbgg'),
    Member(
        key: 'ohwayo',
        name: '오화요',
        group: Group.honeyz,
        chzzkBroadcastId: '65a53076fe1a39636082dd6dba8b8a4b',
        youtubeChannelId: 'UC1RdgfinRXTboGZLZ4xG5Aw'),
  ];

  static const List<Member> acaxiaMembers = [
    Member(
        key: 'popopopo',
        name: '포포포포',
        group: Group.acaxia,
        chzzkBroadcastId: '3e3781d3bd20dadc2f6f6d5d30091195',
        youtubeChannelId: 'UCXE5gQZ5WIbtT6FJtG2g5ag'),
    Member(
        key: 'violetaMone',
        name: '비올레타 모네',
        group: Group.acaxia,
        chzzkBroadcastId: '5c897b3e639045ca6e314bbaff991f73',
        youtubeChannelId: 'UC0dF0Yr7PVddxuIHp_xsFZg'),
    Member(
        key: 'blaireRose',
        name: '블레어 로즈',
        group: Group.acaxia,
        chzzkBroadcastId: 'dae2de8eaa005a59163f2e4c045e1aa1',
        youtubeChannelId: 'UC4RqkMZg4xRy0gWizubvPLw'),
    Member(
        key: 'hasiyo',
        name: '하시요',
        group: Group.acaxia,
        chzzkBroadcastId: 'b33c957eac9335d38e4043c3dca97675',
        youtubeChannelId: 'UCkmb3uZxHAx10m7QR8XJSpQ'),
    Member(
        key: 'ryushiho',
        name: '류시호',
        group: Group.acaxia,
        chzzkBroadcastId: 'f36320c432d9f06095ce2cfbbf681c26',
        youtubeChannelId: 'UC-9fPSlVjMqG3zwbRT2XhXA'),
  ];

  static const List<Member> lymsltMembers = [
    Member(
        key: 'ziyu',
        name: '지유',
        group: Group.lymslt,
        chzzkBroadcastId: 'd49ea46669f01de0bad6dbeb197c14fd',
        youtubeChannelId: 'UCoiobPII1RabqfDv41VxrJg'),
    Member(
        key: 'chaerin',
        name: '채린',
        group: Group.lymslt,
        chzzkBroadcastId: '10c977b83435df8a3f216b4f81e6bf13',
        youtubeChannelId: 'UCzafnOGhtBvE8ZkZSLwGZ9A'),
    Member(
        key: 'kaya',
        name: '카야',
        group: Group.lymslt,
        chzzkBroadcastId: 'ddcb26d75f28402d77bfc943c4aed575',
        youtubeChannelId: 'UCS9NBu_YZbODJoMR2n--Hnw'),
    Member(
        key: 'youngyoung',
        name: '영영',
        group: Group.lymslt,
        chzzkBroadcastId: '933988403fe8a6b724920aee3e190dfe',
        youtubeChannelId: 'UCgwsiRyUBAteGNXEBanpoUw'),
  ];

  /// 그룹별 멤버 카탈로그 (인스턴스 없이 — 백그라운드 isolate의 위젯 갱신용)
  static List<Member> catalogOf(Group group) => switch (group) {
        Group.honeyz => honeyzMembers,
        Group.acaxia => acaxiaMembers,
        Group.lymslt => lymsltMembers,
      };

  /// 그룹별 멤버 목록
  List<Member> membersOf(Group group) => catalogOf(group);

  /// 선택 그룹의 멤버 목록 (선택 전이면 빈 목록)
  List<Member> get selectedMembers {
    final group = selectedGroup.value;
    return group == null ? const [] : membersOf(group);
  }

  /// 모든 그룹 합본 (통합 LIVE 등)
  List<Member> get allMembers =>
      [for (final group in Group.values) ...catalogOf(group)];

  /// 캐시된 멤버 프로필 (Firestore 문서). 아직 로드 전이거나 문서가 없으면 null.
  StreamerModel? streamerOf(Group group, String key) => streamersOf(group)[key];

  /// 그룹의 스케줄 캐시 (member.key → 스케줄, Obx 구독용)
  RxMap<String, ScheduleModel> schedulesOf(Group group) => _schedules[group]!;

  /// 그룹의 멤버 프로필 캐시 (member.key → 프로필, Obx 구독용)
  RxMap<String, StreamerModel> streamersOf(Group group) => _streamers[group]!;

  /// 그룹의 라이브 상태 캐시 (member.key → 상태, Obx 구독용)
  RxMap<String, LiveCheckModel> liveStatusOf(Group group) =>
      _liveStatus[group]!;

  /// 컬렉션의 모든 문서를 문서 ID(= 멤버 key) 기준 Map으로 반환.
  /// 멤버-문서 매칭을 O(n²) 중첩 루프 대신 O(1) 조회로 처리하기 위함.
  ///
  /// 조회 실패(오프라인·unavailable 등) 시 null. 호출부는 캐시를 그대로 두고
  /// 다음 호출에서 재시도한다 — 예외를 그대로 던지면 fire-and-forget 호출부
  /// (initState·RefreshIndicator·onTap)에서 아무도 잡지 못해 fatal로 집계된다.
  Future<({Map<String, Map<String, dynamic>> docs, bool fromCache})?>
      _fetchDocsByKey(String collection) async {
    try {
      // 타임아웃이 없으면 불안정 네트워크에서 호출부(그룹 선택 버튼 등)가
      // 무한정 "로딩 중"에 갇힌다 — 집계/치지직 조회와 동일한 8초 상한.
      final snapshot = await _queryOnline(_fireStore.collection(collection));
      return (
        docs: {for (final doc in snapshot.docs) doc.id: doc.data()},
        // 오프라인이라 로컬 캐시로 답한 경우 — 화면에는 쓰되 호출부가 "방금
        // 서버에서 읽음"으로 기록하지 않게 알린다.
        fromCache: snapshot.metadata.isFromCache,
      );
    } on OfflineEmptyResultException {
      developer.log(
        'Firestore 컬렉션이 비어 있고 캐시 응답 → 오프라인으로 판단: $collection',
        name: 'GlobalController',
      );
      return null;
    } catch (e, st) {
      developer.log(
        'Firestore 컬렉션 조회 실패: $collection',
        name: 'GlobalController',
        error: e,
        stackTrace: st,
      );
      // 타임아웃은 일시적 네트워크 문제 — Crashlytics 노이즈로 남기지 않는다
      // (치지직 폴링의 일시 오류 정책과 동일).
      if (e is! TimeoutException) {
        unawaited(FirebaseCrashlytics.instance.recordError(
          e,
          st,
          reason: 'Firestore 컬렉션 조회 실패 ($collection)',
          fatal: false,
        ));
      }
      return null;
    }
  }

  /// 타임아웃을 건 Firestore 조회. 서버에 닿지 못한 빈 결과는
  /// [OfflineEmptyResultException]으로 던진다.
  ///
  /// 오프라인에서 로컬 캐시까지 비어 있으면 Firestore는 예외를 던지지 않고
  /// "빈 스냅샷"을 성공으로 돌려준다. 그대로 통과시키면 네트워크 실패가
  /// "데이터가 없음"으로 둔갑해, 캐시를 빈 값으로 덮어쓰거나(TimedCache는
  /// 10분간) 사용자에게 아무 안내도 못 한다. 문서가 있는 캐시 응답은 그대로
  /// 쓴다 — 오프라인에서도 화면이 보여야 한다.
  Future<QuerySnapshot<Map<String, dynamic>>> _queryOnline(
      Query<Map<String, dynamic>> query) async {
    final snapshot = await query.get().timeout(_requestTimeout);
    if (snapshot.docs.isEmpty && snapshot.metadata.isFromCache) {
      throw const OfflineEmptyResultException();
    }
    return snapshot;
  }

  /// 프로필 보조 조회의 실패를 Crashlytics에 non-fatal로 남기고 그대로 던진다.
  /// 화면은 실패 시 섹션을 숨길 뿐이라, 기록하지 않으면 인덱스 누락 같은
  /// 지속적 실패가 아무 신호 없이 묻힌다. 오프라인·타임아웃은 노이즈라 제외.
  Future<T> _reportingQueryError<T>(
      String collection, Future<T> Function() query) async {
    try {
      return await query();
    } catch (e, st) {
      if (e is! OfflineEmptyResultException && e is! TimeoutException) {
        unawaited(FirebaseCrashlytics.instance.recordError(
          e,
          st,
          reason: 'Firestore 조회 실패 ($collection)',
          fatal: false,
        ));
      }
      rethrow;
    }
  }

  /// 조회에 실패했고 화면에 보여줄 캐시도 없을 때만 사용자에게 알린다.
  /// 캐시가 남아 있으면 화면은 멀쩡하므로(새로고침 실패 등) 조용히 넘어간다.
  void _notifyLoadFailed() {
    showAppSnackBar('데이터를 불러오지 못했습니다. 네트워크 연결을 확인해 주세요.');
  }

  Future<Map<String, ScheduleModel>> loadScheduleFireStore(
      {bool forceRefresh = false}) async {
    final group = selectedGroup.value;
    if (group == null) return {};
    final collection = group.scheduleCollection;

    final cache = schedulesOf(group);
    if (forceRefresh ||
        cache.isEmpty ||
        isScheduleStale(_scheduleLoadedAt[group], DateTime.now())) {
      // 보여줄 캐시가 있으면 새로고침 중에도 화면은 그대로 둔다.
      if (cache.isEmpty) scheduleStatus[group] = LoadStatus.loading;
      final fetched = await _fetchDocsByKey(collection);
      // 조회 실패 시 기존 캐시를 빈 값으로 덮어쓰지 않는다.
      if (fetched != null) {
        final docsByKey = fetched.docs;
        // member.key로 조회하는 맵으로 보관한다. 문서가 없는 멤버는 맵에 없을 뿐이며,
        // UI는 카탈로그를 순서·구성의 단일 소스로 삼아 "스케줄 등록 전"으로 표시한다.
        cache.value = {
          for (final member in membersOf(group))
            if (docsByKey[member.key] != null)
              member.key: ScheduleModel.fromJson(docsByKey[member.key]!),
        };
        // 오프라인 캐시 응답이면 시각을 찍지 않는다 — 찍으면 네트워크가 돌아와도
        // scheduleMaxAge 동안 다시 읽지 않아 지난 스케줄이 남는다.
        if (!fetched.fromCache) _scheduleLoadedAt[group] = DateTime.now();
        scheduleStatus[group] = LoadStatus.loaded;
      } else if (cache.isEmpty) {
        scheduleStatus[group] = LoadStatus.failed;
        _notifyLoadFailed();
      }
    }
    return cache;
  }

  Future<Map<String, StreamerModel>> loadStreamerFireStore(
      {bool forceRefresh = false}) async {
    final group = selectedGroup.value;
    if (group == null) return {};

    final cache = streamersOf(group);
    if (forceRefresh ||
        cache.isEmpty ||
        isStreamerStale(_streamersLoadedAt[group], DateTime.now())) {
      final fetched = await _fetchDocsByKey(group.streamerCollection);
      // 조회 실패 시 기존 캐시를 빈 값으로 덮어쓰지 않는다.
      if (fetched != null) {
        final docsByKey = fetched.docs;
        // member.key로 조회하는 맵으로 보관한다. 문서가 없는 멤버는 맵에 없을 뿐이며,
        // UI는 이름/프로필을 카탈로그에서 가져오므로(group_page) 누락돼도 안전하다.
        cache.value = {
          for (final member in membersOf(group))
            if (docsByKey[member.key] != null)
              member.key: StreamerModel.fromJson(docsByKey[member.key]!),
        };
        // 오프라인 캐시 응답이면 시각을 찍지 않는다 (스케줄과 같은 이유).
        if (!fetched.fromCache) _streamersLoadedAt[group] = DateTime.now();
      } else if (cache.isEmpty) {
        _notifyLoadFailed();
      }
    }
    return cache;
  }

  // 멤버 프로필 보조 데이터(지난 방송 10건 + 팔로워 30건) 세션 캐시. 프로필을
  // 열 때마다 Firestore를 40건씩 읽지 않게 10분간 재사용한다 — 값이 바뀌는
  // 주기(방송 종료·하루 1회 기록)보다 짧아 신선도 문제는 없다. 앱 재시작 시 비움.
  static const Duration _profileCacheTtl = Duration(minutes: 10);
  final _sessionsCache = TimedCache<List<LiveSessionModel>>(_profileCacheTtl);
  final _followersCache =
      TimedCache<List<FollowerPointModel>>(_profileCacheTtl);

  /// 멤버의 지난 방송 세션을 최신순으로 조회한다 (서버 pollLiveStatus가
  /// 방송 종료 시 `live_history/{memberKey}/sessions/`에 기록).
  /// 실패(오프라인 빈 결과 포함) 시 예외를 던진다 — 화면(FutureBuilder)이 섹션
  /// 숨김으로 처리하고, 캐시에 남지 않아 프로필을 다시 열면 재시도된다.
  Future<List<LiveSessionModel>> fetchRecentSessions(String memberKey,
      {int limit = 5}) {
    Future<List<LiveSessionModel>> fetch() async {
      final snapshot = await _queryOnline(_fireStore
          .collection('live_history')
          .doc(memberKey)
          .collection('sessions')
          .orderBy('endedAt', descending: true)
          .limit(limit));
      return [
        for (final doc in snapshot.docs) LiveSessionModel.fromJson(doc.data()),
      ];
    }

    return _sessionsCache.getOrFetch(
        '$memberKey:$limit', () => _reportingQueryError('live_history', fetch));
  }

  /// 멤버의 치지직 팔로워 수 일별 기록을 최신순으로 조회한다 (서버
  /// recordFollowerCounts가 매일 `follower_history/{memberKey}/daily/`에 기록).
  /// 실패(오프라인 빈 결과 포함) 시 예외를 던진다 — 화면(FutureBuilder)이 섹션
  /// 숨김으로 처리하고, 캐시에 남지 않아 프로필을 다시 열면 재시도된다.
  Future<List<FollowerPointModel>> fetchFollowerHistory(String memberKey,
      {int limit = 30}) {
    Future<List<FollowerPointModel>> fetch() async {
      final snapshot = await _queryOnline(_fireStore
          .collection('follower_history')
          .doc(memberKey)
          .collection('daily')
          // 문서 ID(yyyyMMdd) 역순 정렬은 복합 인덱스가 필요해, 인덱스 없이는
          // FAILED_PRECONDITION으로 실패했다(섹션이 늘 숨겨짐). 서버가 함께 쓰는
          // recordedAt은 단일 필드라 자동 인덱스로 같은 순서를 얻는다.
          .orderBy('recordedAt', descending: true)
          .limit(limit));
      return [
        for (final doc in snapshot.docs)
          if (FollowerPointModel.fromDoc(doc.id, doc.data()) case final p?) p,
      ];
    }

    return _followersCache.getOrFetch('$memberKey:$limit',
        () => _reportingQueryError('follower_history', fetch));
  }

  Future<Map<String, LiveCheckModel>> liveCheck(
      {bool forceRefresh = false}) async {
    final group = selectedGroup.value;
    if (group == null) return {};

    final cache = liveStatusOf(group);
    if (forceRefresh || cache.isEmpty) {
      await refreshLiveStatus();
    }
    return cache;
  }

  // 진행 중인 라이브 갱신과 그 범위(그룹, 전체면 null).
  // 홈 진입·LIVE 탭·2분 타이머·포그라운드 복귀·위젯 갱신 푸시가 겹치면 같은
  // 요청이 여러 벌 나가고, 늦게 끝난 직접 폴링이 그 사이 받은 더 새로운
  // 서버 집계를 덮어썼다 — 범위가 겹치면 진행 중인 갱신을 공유한다.
  Future<void>? _liveRefreshInFlight;
  Group? _liveRefreshScope;

  /// 현재 선택된 그룹의 라이브 상태를 새로 조회해서 교체.
  /// 서버 집계 문서는 양쪽 그룹을 한 번에 채우므로, 성공 시 그대로 반환하고
  /// 실패(문서 없음/오래됨/오류) 시에만 선택 그룹을 직접 폴링한다.
  Future<void> refreshLiveStatus() {
    final group = selectedGroup.value;
    if (group == null) return Future.value();
    final inFlight = _liveRefreshInFlight;
    if (inFlight != null &&
        (_liveRefreshScope == null || _liveRefreshScope == group)) {
      return inFlight;
    }
    return _trackLiveRefresh(group, () async {
      if (await _refreshFromServerAggregate()) return;
      await _refreshGroupLiveStatus(group);
    });
  }

  /// 양쪽 그룹(허니즈+아카시아)의 라이브 상태를 동시에 갱신 (통합 LIVE 화면용).
  /// 서버 집계 우선, 실패 시 두 그룹을 직접 폴링으로 폴백.
  Future<void> refreshAllLiveStatus() {
    final inFlight = _liveRefreshInFlight;
    if (inFlight != null && _liveRefreshScope == null) return inFlight;
    return _trackLiveRefresh(null, () async {
      // 단일 그룹 갱신이 진행 중이면 끝난 뒤 시작해 결과 순서가 뒤집히지 않게 한다.
      if (inFlight != null) await inFlight.catchError((Object _) {});
      if (await _refreshFromServerAggregate()) return;
      await Future.wait(Group.values.map(_refreshGroupLiveStatus));
    });
  }

  /// 위젯 갱신 푸시(방송 시작·종료)를 받았을 때의 전체 갱신. 진행 중인 갱신에
  /// 그대로 합류하면, 그 갱신이 서버가 문서를 쓰기 전에 읽은 것일 때 변경이 다음
  /// 타이머(최대 2분)까지 화면에 안 나온다 — 끝나길 기다린 뒤 새로 읽는다.
  Future<void> refreshAllLiveStatusAfterPush() async {
    final inFlight = _liveRefreshInFlight;
    if (inFlight != null) await inFlight.catchError((Object _) {});
    await refreshAllLiveStatus();
  }

  Future<void> _trackLiveRefresh(
      Group? scope, Future<void> Function() refresh) {
    late final Future<void> tracked;
    tracked = refresh().whenComplete(() {
      if (identical(_liveRefreshInFlight, tracked)) {
        _liveRefreshInFlight = null;
      }
    });
    _liveRefreshInFlight = tracked;
    _liveRefreshScope = scope;
    return tracked;
  }

  /// 서버 집계 문서(`live_status/current`)에서 양쪽 그룹 상태를 채운다.
  ///
  /// 성공하면 true. 문서가 없거나(서버 미배포), 너무 오래됐거나(서버 폴링 중단),
  /// 집계가 비었거나(문서 초기화·형식 오류), 조회에 실패하면 false를 반환해
  /// 호출부가 치지직 직접 폴링으로 폴백하게 한다.
  Future<bool> _refreshFromServerAggregate() async {
    try {
      final snapshot = await _fireStore
          .doc(_liveStatusDocPath)
          .get()
          .timeout(_requestTimeout);
      final data = snapshot.data();
      if (data == null) {
        pushServiceDown.value = true; // 문서 자체가 없음 = 서버가 쓴 적 없음
        return false;
      }

      // 서버 폴링이 멈췄으면(문서가 오래됨) 신선한 직접 폴링으로 폴백한다.
      final now = DateTime.now();
      if (isAggregateStale(data['updatedAt'], now, serverStatusMaxAge)) {
        // 오프라인에서 로컬 캐시로 받은 문서는 서버 상태를 말해주지 않는다.
        // 429 백오프로 잠시 쉬는 중인 것도 중단이 아니다(스케줄·생일 푸시는 정상).
        if (!snapshot.metadata.isFromCache) {
          pushServiceDown.value =
              isAggregateStale(data['updatedAt'], now, pushDownMaxAge) &&
                  !isServerBackingOff(data['rateLimitedUntil'], now);
        }
        return false;
      }
      pushServiceDown.value = false;

      final members =
          (data['members'] as Map?)?.cast<String, dynamic>() ?? const {};
      final caches = liveCachesFromAggregate(members);
      if (caches == null) return false;
      for (final group in Group.values) {
        liveStatusOf(group).value = caches[group]!;
        // 집계에 없는 멤버도 "비방송"으로 확인된 것이다.
        for (final member in membersOf(group)) {
          _liveObservedAt[member.key] = now;
        }
      }
      if (liveUnavailableGroups.isNotEmpty) liveUnavailableGroups.clear();
      lastSessions.value = lastSessionsFromAggregate(data['lastSessions']);
      _pushLiveWidget();
      return true;
    } catch (e, st) {
      // 일시적 오류 등은 조용히 폴백 (치지직 직접 폴링이 폴백으로 남는다).
      developer.log(
        '서버 라이브 집계 조회 실패 → 치지직 직접 폴링으로 폴백',
        name: 'GlobalController',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  /// 서버 집계 문서(`live_status/current`)가 오래됐는지(stale) 판정한다.
  /// [updatedAt]이 `Timestamp`이고 [now]와의 차이가 [maxAge]를 초과하면 true
  /// (= 서버 폴링 중단 의심 → 호출부가 치지직 직접 폴링으로 폴백).
  ///
  /// updatedAt이 Timestamp가 아니면(null/누락/형식 오류) false를 반환한다 —
  /// 현재는 이 경우를 "오래되지 않음"으로 보아 집계 데이터를 그대로 사용한다.
  /// (Firestore 읽기와 분리된 순수 판정 — 테스트 대상)
  ///
  /// [LiveWidgetService.refreshFromServer]도 이 판정을 공유한다 — 위젯은 앱과
  /// 달리 직접 폴링 폴백이 없어, 오래된 집계를 그대로 그리면 멈춘 상태가 남는다.
  static bool isAggregateStale(
      Object? updatedAt, DateTime now, Duration maxAge) {
    return updatedAt is Timestamp &&
        now.difference(updatedAt.toDate()) > maxAge;
  }

  /// 서버가 치지직 429/403 백오프로 폴링을 쉬는 중인지 (`rateLimitedUntil`,
  /// epoch ms). 백오프 동안 집계 문서는 갱신되지 않아 오래돼 보이지만 서버는
  /// 살아 있다. 백오프가 끝난 뒤 첫 폴링이 문서를 다시 쓸 때까지의 여유로
  /// [serverStatusMaxAge]를 더 본다. (순수 판정 — 테스트 대상)
  @visibleForTesting
  static bool isServerBackingOff(Object? rateLimitedUntil, DateTime now) {
    if (rateLimitedUntil is! num) return false;
    return now.millisecondsSinceEpoch <
        rateLimitedUntil + serverStatusMaxAge.inMilliseconds;
  }

  /// 서버 집계 members를 그룹별 캐시 값으로 변환한다. 어느 한 그룹이라도 채우지
  /// 못하면(문서 초기화 직후·형식 오류) null — 홈은 "빈 맵 = 로딩 중"으로
  /// 그리므로, 빈 집계를 성공으로 취급해 캐시를 {}로 덮으면 직접 폴링 폴백이
  /// 막혀 스피너가 영영 사라지지 않는다. 정상 집계는 서버가 매 주기 멤버 전원을
  /// 기록하므로 어느 그룹도 비지 않는다. (순수 변환 — 테스트 대상)
  @visibleForTesting
  Map<Group, Map<String, LiveCheckModel>>? liveCachesFromAggregate(
      Map<String, dynamic> members) {
    final caches = {
      for (final group in Group.values)
        group: liveStatusFromAggregate(group, members),
    };
    if (caches.values.any((c) => c.isEmpty)) return null;
    return caches;
  }

  /// 서버 집계 members 맵을 `member.key → 상태` 맵으로 변환한다.
  /// 문서에 없는(또는 형식이 맞지 않는) 멤버는 결과에 넣지 않는다 — 소비 측이
  /// "없음 = 비방송"으로 다루므로 인덱스 정렬 불변식 없이도 안전하다.
  /// (Firestore 읽기와 분리된 순수 변환 — 테스트 대상)
  @visibleForTesting
  Map<String, LiveCheckModel> liveStatusFromAggregate(
      Group group, Map<String, dynamic> members) {
    return {
      for (final member in membersOf(group))
        if (members[member.key] is Map)
          member.key: LiveCheckModel.fromJson(
              (members[member.key] as Map).cast<String, dynamic>()),
    };
  }

  /// 지정한 그룹의 라이브 상태를 직접 폴링해 갱신한다 ([mergeDirectPoll] 참고).
  /// 전원 실패면 [liveUnavailableGroups]에 표시하고, 위젯은 기존 스냅샷을 둔다.
  Future<void> _refreshGroupLiveStatus(Group group) async {
    final members = membersOf(group);
    final results = await Future.wait(
      members.map((m) => _chzzk.fetchLiveStatus(m.chzzkBroadcastId)),
    );

    final now = DateTime.now();
    for (var i = 0; i < members.length; i++) {
      if (results[i] != null) _liveObservedAt[members[i].key] = now;
    }

    final cache = liveStatusOf(group);
    final merged = mergeDirectPoll(members, results, cache,
        observedAt: _liveObservedAt, now: now);
    cache.value = merged.statuses;
    if (merged.allFailed) {
      if (!liveUnavailableGroups.contains(group)) {
        liveUnavailableGroups.add(group);
      }
      return;
    }
    if (liveUnavailableGroups.contains(group)) {
      liveUnavailableGroups.remove(group);
    }
    _pushLiveWidget();
  }

  /// 직접 폴링 결과([results], 실패는 null)를 기존 캐시([previous])와 합친다.
  ///
  /// 실패한 멤버는 직전 값을 유지하고(서버 폴링과 같은 정책 — 일시 오류로 방송
  /// 중인 멤버가 사라졌다 나타나지 않게), 직전 값도 없으면 `CLOSE`로 채운다.
  /// 맵을 비우지 않아야 UI가 "로딩 중(맵 비어있음)"을 벗어난다. 전원 실패
  /// 여부는 [allFailed]로 알려 화면이 "확인 불가"를 표시하게 한다.
  ///
  /// 직전 값은 마지막 확인([observedAt])이 [serverStatusMaxAge] 이내일 때만
  /// 유지한다(2분 폴링 두 번 실패까지). 그보다 오래 실패하면 `CLOSE`로 만료해,
  /// 한 멤버만 계속 실패할 때 끝난 방송이 "방송 중"으로 남지 않게 한다.
  /// (네트워크와 분리된 순수 병합 — 테스트 대상)
  @visibleForTesting
  static ({Map<String, LiveCheckModel> statuses, bool allFailed})
      mergeDirectPoll(List<Member> members, List<LiveCheckModel?> results,
          Map<String, LiveCheckModel> previous,
          {required Map<String, DateTime> observedAt, required DateTime now}) {
    LiveCheckModel? carried(String key) {
      final at = observedAt[key];
      if (at == null || now.difference(at) > serverStatusMaxAge) return null;
      return previous[key];
    }

    return (
      statuses: {
        for (var i = 0; i < members.length; i++)
          members[i].key: results[i] ??
              carried(members[i].key) ??
              LiveCheckModel(status: 'CLOSE', liveTitle: null),
      },
      allFailed: results.every((r) => r == null),
    );
  }

  /// 홈스크린 위젯에 현재 라이브 상태(양 그룹 합본)를 반영한다. 라이브 캐시가
  /// 바뀌는 두 경로(서버 집계·직접 폴링) 끝에서 호출. 실패는 서비스가 흡수한다.
  ///
  /// 한 그룹만 직접 폴링한 경우(집계가 오래됐을 때의 폴백)에는 다른 그룹 캐시가
  /// 비었거나 오래됐을 수 있다. 그대로 합쳐 "방금 갱신"으로 쓰면 위젯에서 다른
  /// 그룹의 방송 중 멤버가 사라지므로, 두 그룹 모두 최근에 확인했을 때만 쓴다.
  void _pushLiveWidget() {
    final now = DateTime.now();
    final allGroupsFresh = Group.values
        .every((g) => hasRecentObservation(membersOf(g), _liveObservedAt, now));
    if (!allGroupsFresh) return;
    unawaited(LiveWidgetService.push(
        {for (final g in Group.values) ...liveStatusOf(g)}));
  }

  /// [members] 중 한 명이라도 [serverStatusMaxAge] 안에 확인됐는지 — 그 그룹을
  /// 최근에 조회했다는 뜻이다. (순수 판정 — 테스트 대상)
  @visibleForTesting
  static bool hasRecentObservation(
      List<Member> members, Map<String, DateTime> observedAt, DateTime now) {
    return members.any((m) {
      final at = observedAt[m.key];
      return at != null && now.difference(at) <= serverStatusMaxAge;
    });
  }

  /// 두 그룹을 통합한 현재 방송 중(LIVE) 멤버 목록.
  /// 시청자 수 내림차순으로 정렬되며, isLive인 멤버만 포함한다.
  List<LiveMemberEntry> get liveMembersAcrossGroups {
    final entries = <LiveMemberEntry>[];

    void collect(List<Member> members, Map<String, LiveCheckModel> statuses) {
      for (final member in members) {
        final status = statuses[member.key];
        if (status != null && status.isLive) {
          entries.add(LiveMemberEntry(
            group: member.group,
            memberKey: member.key,
            memberName: member.name,
            assetPath: member.profileAssetPath,
            broadcastId: member.chzzkBroadcastId,
            status: status,
          ));
        }
      }
    }

    for (final group in Group.values) {
      collect(membersOf(group), liveStatusOf(group));
    }

    // 시청자 수 내림차순 (null은 0으로 취급해 뒤로)
    entries.sort((a, b) => (b.status.concurrentUserCount ?? 0)
        .compareTo(a.status.concurrentUserCount ?? 0));

    return entries;
  }

  /// 지정 그룹의 카탈로그 순서대로 스케줄 이미지 URL을 나열한다.
  /// 문서가 없거나 이미지가 비어 있는 멤버는 빈 문자열이 되므로, 결과 길이·순서가
  /// 항상 `membersOf(group)`과 일치한다 — 소비 측이 인덱스로 멤버 이름과 짝지어도
  /// 어긋나지 않는다. (문서 없는 멤버를 걸러낸 리스트를 쓰면 그 뒤 멤버들의 이름이
  ///  한 칸씩 밀려 다른 멤버의 스케줄에 엉뚱한 이름이 붙는다.)
  List<String> scheduleImageUrlsOf(Group group) {
    final cache = schedulesOf(group);
    return [
      for (final member in membersOf(group))
        cache[member.key]?.scheduleURL ?? '',
    ];
  }

  /// 집계 문서의 lastSessions(멤버 key → 세션 맵)를 모델 맵으로 변환한다.
  /// 필드가 없거나(구버전 서버) 형식이 다르면 빈 맵. (순수 변환 — 테스트 대상)
  @visibleForTesting
  static Map<String, LiveSessionModel> lastSessionsFromAggregate(Object? raw) {
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        if (entry.key is String && entry.value is Map)
          entry.key as String: LiveSessionModel.fromJson(
              (entry.value as Map).cast<String, dynamic>()),
    };
  }

  /// 홈 "오늘 방송했어요": 오늘(기기 로컬 날짜) 방송을 마쳤고 지금은 방송 중이
  /// 아닌 멤버를 종료 시각 내림차순으로 반환한다. [now]는 테스트용 주입.
  List<({Member member, LiveSessionModel session})> endedTodaySessions(
      Group group,
      {DateTime? now}) {
    final today = now ?? DateTime.now();
    final live = liveStatusOf(group);
    final result = <({Member member, LiveSessionModel session})>[];
    for (final member in membersOf(group)) {
      final session = lastSessions[member.key];
      final ended = session?.endedAt;
      if (session == null || ended == null) continue;
      if (ended.year != today.year ||
          ended.month != today.month ||
          ended.day != today.day) {
        continue;
      }
      // 이미 다시 방송 중이면 "지금 방송 중" 카드가 담당한다.
      if (live[member.key]?.isLive == true) continue;
      result.add((member: member, session: session));
    }
    result.sort((a, b) => b.session.endedAt!.compareTo(a.session.endedAt!));
    return result;
  }

  /// 지정 그룹의 다가오는 생일 (가까운 순). birthday 미설정 멤버는 제외.
  /// Member(이름/에셋)와 StreamerModel(생일)을 member.key로 매칭한다.
  List<BirthdayEntry> upcomingBirthdays(Group group) {
    final streamers = streamersOf(group);

    final entries = <BirthdayEntry>[];
    for (final member in membersOf(group)) {
      final streamer = streamers[member.key];
      if (streamer == null) continue;
      final days = streamer.daysUntilBirthday;
      final label = streamer.birthdayLabel;
      if (days == null || label == null) continue;
      entries.add(BirthdayEntry(
        group: group,
        memberKey: member.key,
        memberName: member.name,
        assetPath: member.profileAssetPath,
        daysUntil: days,
        dateLabel: label,
      ));
    }

    entries.sort((a, b) => a.daysUntil.compareTo(b.daysUntil));
    return entries;
  }
}
