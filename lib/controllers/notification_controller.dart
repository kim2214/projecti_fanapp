import 'dart:async';
import 'dart:convert';

import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:projecti_fan_app/controllers/global_controller.dart';
import 'package:projecti_fan_app/model/group.dart';
import 'package:projecti_fan_app/model/live_notification_mode.dart';
import 'package:projecti_fan_app/model/member_catalog.dart';
import 'package:projecti_fan_app/model/notification_target.dart';
import 'package:projecti_fan_app/theme/app_colors.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:projecti_fan_app/utils/external_link.dart';

/// 푸시 알림(FCM) 권한·토픽 구독을 관리하고 설정을 기기에 영속화한다.
///
/// - 스케줄 알림: 그룹별 토픽(`schedule_<그룹 id>` — 예: `schedule_honeyz`). 그룹별 on/off,
///   기본 ON. 생일 푸시도 이 토픽으로 온다.
/// - 라이브 알림: 멤버별 토픽(`live_<memberKey>`). 서버 폴링(Cloud Function
///   pollLiveStatus)이 방송 시작을 감지해 발송한다. 구독 범위는 [liveMode]
///   (전체 / 최애만(기본) / 끄기 — [LiveNotificationMode])가 정하고, 최애 목록이
///   바뀌면 [FavoritesController]가 [syncLiveSubscriptions]로 알려준다.
class NotificationController extends GetxController {
  // 토픽 구독/해제·오류 기록은 테스트에서 주입할 수 있게 함수로 받는다.
  // 프로덕션(main)은 인자 없이 생성하므로 FCM·Crashlytics를 그대로 쓴다.
  NotificationController({
    Future<void> Function(String topic)? subscribeToTopic,
    Future<void> Function(String topic)? unsubscribeFromTopic,
    void Function(Object error, StackTrace stack, String reason)? reportError,
    Future<AuthorizationStatus> Function()? authorizationStatus,
  }) : _authorizationStatus = authorizationStatus ?? _fcmAuthorizationStatus,
       _subscribe =
           subscribeToTopic ??
           ((topic) => FirebaseMessaging.instance.subscribeToTopic(topic)),
       _unsubscribe =
           unsubscribeFromTopic ??
           ((topic) => FirebaseMessaging.instance.unsubscribeFromTopic(topic)),
       _reportError = reportError ?? _reportToCrashlytics;

  final Future<void> Function(String topic) _subscribe;
  final Future<void> Function(String topic) _unsubscribe;
  final void Function(Object error, StackTrace stack, String reason)
  _reportError;
  final Future<AuthorizationStatus> Function() _authorizationStatus;

  static Future<AuthorizationStatus> _fcmAuthorizationStatus() async =>
      (await FirebaseMessaging.instance.getNotificationSettings())
          .authorizationStatus;

  static void _reportToCrashlytics(
    Object error,
    StackTrace stack,
    String reason,
  ) {
    unawaited(
      FirebaseCrashlytics.instance.recordError(
        error,
        stack,
        reason: reason,
        fatal: false,
      ),
    );
  }

  static const String _prefsPrefix = 'noti_schedule_'; // + group

  /// 라이브 알림 모드 영속화 키 (값은 [LiveNotificationMode.id])
  static const String _liveModePrefsKey = 'noti_live_mode';

  /// 안드로이드 알림 채널 ID — Cloud Function의 channelId와 반드시 일치해야 한다.
  static const String scheduleChannelId = 'schedule_channel';
  static const String liveChannelId = 'live_channel';

  /// 알림 작은 아이콘 — 투명 배경의 단색 실루엣(res/drawable-*). 런처 아이콘은
  /// 불투명한 그림이라 상태 표시줄에서 알아보기 어렵고, 순정 Android에선 단색
  /// 사각형이 된다. 매니페스트의 FCM 기본 아이콘과 같은 리소스를 쓴다.
  static const String _smallIcon = '@drawable/ic_stat_notification';

  /// 현재 구독 중인 라이브 멤버 key 집합(영속). 최애 변경 시 이 집합과 diff해
  /// 추가/해제만 수행하고, 앱 재시작 후에도 실제 구독 상태를 추적한다.
  static const String _liveTopicsKey = 'noti_live_topics';

  final FlutterLocalNotificationsPlugin _localNoti =
      FlutterLocalNotificationsPlugin();

  /// 그룹별 스케줄 알림 on/off 상태
  final RxMap<Group, bool> scheduleEnabled = <Group, bool>{
    for (final group in Group.values) group: true,
  }.obs;

  /// 라이브 알림 모드. 기본은 최애만 — 기존 동작과 동일.
  final Rx<LiveNotificationMode> liveMode = LiveNotificationMode.favorites.obs;
  bool _liveModeLoaded = false;

  /// 마지막으로 전달받은 최애 key 집합 — 모드 변경 시 재조정에 쓴다.
  Set<String> _favoriteKeys = const {};

  bool _initialized = false;

  /// 스케줄·생일 알림 탭으로 열어야 할 화면. 기본 화면([ScreenBaseWidget])이
  /// 꺼내 처리하고 null로 비운다 — 콜드 스타트에선 스플래시가 끝나 기본 화면이
  /// 뜰 때까지 여기서 기다린다.
  final Rxn<NotificationTarget> pendingTarget = Rxn<NotificationTarget>();

  /// 포그라운드 로컬 알림 ID. `notification.hashCode`는 값이 겹치면 이전 알림을
  /// 덮어써 조용히 사라질 수 있어, 매 알림마다 고유하도록 단조 증가시킨다.
  /// 0부터 세면 앱을 다시 켠 뒤 온 알림이 트레이에 남은 이전 실행의 알림을
  /// 덮어쓰므로, 시작값을 현재 시각(초)에서 잡는다. (Android 알림 ID는 32비트
  /// int — 2^30 안에서 시작해 세션 내 증가로는 넘치지 않는다.)
  int _foregroundNotiId =
      (DateTime.now().millisecondsSinceEpoch ~/ 1000) % (1 << 30);

  /// main()에서 Firebase 초기화 직후 1회 호출.
  ///
  /// 각 단계는 서로 독립적이다 — 앞 단계가 실패해도 뒤 단계는 진행한다.
  /// (예전엔 한 단계가 던지면 나머지가 통째로 건너뛰어져, 권한 요청이 실패하면
  ///  스케줄 토픽 구독까지 안 되고 그 실행 동안 알림을 받지 못했다.)
  Future<void> init() async {
    if (_initialized) return;

    await _step(_initLocalNotifications, '로컬 알림 채널 생성');

    // 수신·탭 처리는 권한 다이얼로그나 네트워크를 기다리는 단계보다 먼저 등록한다.
    // 뒤에 두면 느린 네트워크에서 알림을 눌러 앱을 켰을 때 토픽 구독이 끝날
    // 때까지(오프라인이면 연결될 때까지) 해당 화면으로 이동하지 않는다.
    // 포그라운드 수신 시 로컬 알림으로 직접 표시
    FirebaseMessaging.onMessage.listen(showForegroundMessage);

    // 알림 탭(백그라운드/종료 상태)으로 앱이 열렸을 때의 처리
    _setupInteraction();
    await _step(_handleLocalNotificationLaunch, '로컬 알림 탭 콜드스타트 진입 조회');

    await _step(_requestPermission, 'FCM 권한 요청');
    await _step(_loadAndApplySubscriptions, '스케줄 토픽 구독');

    // 모든 단계를 시도한 뒤에만 완료로 표시한다.
    _initialized = true;
  }

  /// 초기화 한 단계를 실행하고, 실패는 non-fatal로만 기록한다.
  /// 어느 단계에서 막혔는지 [label]로 구분할 수 있게 한다.
  Future<void> _step(Future<void> Function() action, String label) async {
    try {
      await action();
    } catch (e, st) {
      _reportError(e, st, '알림 초기화 실패: $label');
    }
  }

  Future<void> _initLocalNotifications() async {
    const androidInit = AndroidInitializationSettings(_smallIcon);
    const initSettings = InitializationSettings(android: androidInit);
    // 포그라운드에서 우리가 직접 띄운 로컬 알림의 탭 콜백.
    await _localNoti.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: _onLocalNotificationTap,
    );

    final androidImpl = _localNoti
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    // 스케줄 알림용 채널 (Android 8.0+)
    const scheduleChannel = AndroidNotificationChannel(
      scheduleChannelId,
      '스케줄 알림',
      description: '멤버 스케줄이 등록되면 알려드립니다.',
      importance: Importance.high,
    );
    await androidImpl?.createNotificationChannel(scheduleChannel);

    // 라이브 알림용 채널 — 스케줄과 분리해 사용자가 개별로 끌 수 있게 한다.
    const liveChannel = AndroidNotificationChannel(
      liveChannelId,
      '라이브 알림',
      description: '최애 멤버가 방송을 시작하면 알려드립니다.',
      importance: Importance.high,
    );
    await androidImpl?.createNotificationChannel(liveChannel);
  }

  Future<void> _requestPermission() async {
    final settings = await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    permissionDenied.value = isDenied(settings.authorizationStatus);
  }

  /// 기기에서 이 앱의 알림이 꺼져 있는지 (권한 거부 또는 시스템 설정에서 끔).
  /// 이때는 앱 안의 스위치를 켜도 알림이 뜨지 않으므로 설정 화면이 먼저 알린다.
  final RxBool permissionDenied = false.obs;

  /// 아직 묻지 않은 상태(notDetermined)는 거부가 아니다. (순수 판정 — 테스트 대상)
  @visibleForTesting
  static bool isDenied(AuthorizationStatus status) =>
      status == AuthorizationStatus.denied ||
      status == AuthorizationStatus.deniedPermanently;

  /// 기기의 알림 권한 상태를 다시 읽는다. 알림 설정을 열 때와, 시스템 설정에
  /// 다녀온 뒤(앱 복귀)에 부른다. 화면 콜백에서 바로 불리므로 던지지 않는다.
  Future<void> refreshPermissionStatus() async {
    try {
      permissionDenied.value = isDenied(await _authorizationStatus());
    } catch (e, st) {
      _reportError(e, st, '알림 권한 상태 조회 실패');
    }
  }

  /// 저장된 설정을 읽어 스케줄 토픽 구독 상태를 동기화한다.
  Future<void> _loadAndApplySubscriptions() async {
    final prefs = await SharedPreferences.getInstance();
    // 저장값을 먼저 전부 화면 상태에 반영한다 — 구독은 네트워크를 기다리므로,
    // 번갈아 하면 앞 그룹 구독이 끝나기 전까지 뒤 그룹 스위치가 기본값(켜짐)으로 보인다.
    for (final group in Group.values) {
      // 저장 키·토픽은 그룹 id 문자열 (기존 설정과 호환).
      scheduleEnabled[group] =
          prefs.getBool('$_prefsPrefix${group.id}') ?? true; // 기본 ON
    }
    for (final group in Group.values) {
      await _applySubscription(group, scheduleEnabled[group] ?? true);
    }
    // 홈 위젯 즉시 갱신용 무음 data 푸시 토픽 — 알림을 띄우지 않으므로 사용자
    // 설정과 무관하게 항상 구독한다 (위젯 미설치 기기는 수신 후 바로 무시).
    await _subscribe(widgetRefreshTopic);
  }

  /// 서버(pollLiveStatus)가 방송 중 멤버 집합이 바뀔 때 보내는 무음 푸시 토픽.
  static const String widgetRefreshTopic = 'live_widget';
  static const String widgetRefreshType = 'widget_refresh';

  Future<void> _applySubscription(Group group, bool enabled) async {
    final topic = 'schedule_${group.id}';
    if (enabled) {
      await _subscribe(topic);
    } else {
      await _unsubscribe(topic);
    }
  }

  /// 그룹별 스케줄 알림 켜기/끄기 — 토픽 구독과 설정 저장을 함께 처리한다.
  ///
  /// 설정을 먼저 저장하고 구독은 그다음에 시도한다. 구독이 실패해도(오프라인 등)
  /// 다음 실행의 [_loadAndApplySubscriptions]가 저장값대로 다시 맞추므로, 화면의
  /// 스위치·저장값·실제 구독이 어긋난 채 남지 않는다. 설정 화면의 콜백에서
  /// 바로 불리므로 예외를 밖으로 던지지 않는다(던지면 fatal로 오분류된다).
  Future<void> setScheduleEnabled(Group group, bool enabled) async {
    scheduleEnabled[group] = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('$_prefsPrefix${group.id}', enabled);
      await _applySubscription(group, enabled);
    } catch (e, st) {
      _reportError(e, st, '스케줄 알림 설정 반영 실패');
    }
  }

  /// 최애 멤버 목록 변경을 반영한다. [FavoritesController]가 로드/토글 후 호출한다.
  /// 실제 구독 대상은 [liveMode]에 따라 [desiredLiveTopics]가 정한다.
  Future<void> syncLiveSubscriptions(Set<String> favoriteKeys) async {
    _favoriteKeys = favoriteKeys;
    await _reconcileLiveTopics();
  }

  /// 라이브 알림 모드 변경 — 토픽 구독 재조정과 설정 저장을 함께 처리한다.
  ///
  /// 구독 실패는 기록만 한다 — 영속 구독 집합은 성공했을 때만 갱신되므로 다음
  /// 재조정(앱 시작 시 최애 로드 등)에서 다시 시도된다. 설정 화면의 콜백에서
  /// 바로 불리므로 예외를 밖으로 던지지 않는다(던지면 fatal로 오분류된다).
  Future<void> setLiveMode(LiveNotificationMode mode) async {
    liveMode.value = mode;
    _liveModeLoaded = true; // 사용자가 방금 정한 값이 저장값보다 우선
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_liveModePrefsKey, mode.id);
      await _reconcileLiveTopics();
    } catch (e, st) {
      _reportError(e, st, '라이브 알림 모드 반영 실패');
    }
  }

  /// 모드에 따른 라이브 알림 구독 대상 key 집합. (순수 판정 — 테스트 대상)
  @visibleForTesting
  static Set<String> desiredLiveTopics(
    LiveNotificationMode mode,
    Set<String> favoriteKeys,
    List<String> allKeys,
  ) => switch (mode) {
    LiveNotificationMode.off => const {},
    LiveNotificationMode.all => allKeys.toSet(),
    // 졸업 등으로 카탈로그에서 빠진 최애는 구독하지 않는다.
    LiveNotificationMode.favorites => favoriteKeys.intersection(
      allKeys.toSet(),
    ),
  };

  static List<String> get _allMemberKeys => [
    for (final m in MemberCatalog.all) m.key,
  ];

  /// 진행 중인 재조정의 끝. 다음 재조정은 이 뒤에 이어 붙는다.
  Future<void> _reconcileQueue = Future.value();

  /// 재조정을 직렬로 실행한다. 겹쳐 돌면 두 호출이 같은 저장 집합을 읽은 뒤
  /// 마지막에 끝난 쪽이 덮어써, 최애를 빠르게 해제→재지정하면 구독이 빠졌다.
  /// 각 실행은 시작 시점의 최신 모드·최애를 읽으므로 마지막 실행이 최종 상태가 된다.
  Future<void> _reconcileLiveTopics() {
    final run = _reconcileQueue.then((_) => _reconcileLiveTopicsNow());
    // 실패는 호출부(run)로 전달하고, 체인은 끊기지 않게 삼킨다.
    _reconcileQueue = run.catchError((Object _) {});
    return run;
  }

  /// 이번 실행에서 저장된 구독 집합을 실제 구독과 한 번 맞췄는지.
  bool _liveTopicsVerified = false;

  /// 원하는 구독 집합(모드×최애)과 영속된 실제 구독 집합을 diff해 추가/해제할
  /// 토픽만 처리한다 — 중복 구독이나 불필요한 네트워크 호출이 없다.
  ///
  /// 단, 실행 후 첫 재조정은 저장값을 믿지 않고 원하는 토픽을 전부 다시
  /// 구독한다. 저장값은 기기 백업으로 새 기기에 복원되지만 FCM 토큰은 새로
  /// 발급돼 실제 구독은 비어 있다 — diff만 하면 "이미 구독됨"으로 보고 라이브
  /// 알림이 조용히 끊긴다. 구독은 멱등이라 다시 해도 해가 없다(최대 멤버 수만큼).
  Future<void> _reconcileLiveTopicsNow() async {
    final prefs = await SharedPreferences.getInstance();

    // 저장된 모드는 첫 재조정 시점에 지연 로드한다 — FavoritesController의
    // 첫 동기화가 init()보다 먼저 도착해도 저장된 모드가 적용되게.
    if (!_liveModeLoaded) {
      // 모르는 저장값이면 기본(최애만)을 그대로 둔다.
      final saved = LiveNotificationMode.fromId(
        prefs.getString(_liveModePrefsKey),
      );
      if (saved != null) liveMode.value = saved;
      _liveModeLoaded = true;
    }

    final desired = desiredLiveTopics(
      liveMode.value,
      _favoriteKeys,
      _allMemberKeys,
    );
    final current = (prefs.getStringList(_liveTopicsKey) ?? const []).toSet();

    final toSubscribe = _liveTopicsVerified
        ? desired.difference(current)
        : desired;
    for (final key in toSubscribe) {
      await _subscribe('live_$key');
    }
    for (final key in current.difference(desired)) {
      await _unsubscribe('live_$key');
    }
    await prefs.setStringList(_liveTopicsKey, desired.toList());
    _liveTopicsVerified = true;
  }

  /// 포그라운드에서 받은 FCM 메시지를 로컬 알림으로 표시.
  void showForegroundMessage(RemoteMessage message) {
    // 위젯 갱신 무음 푸시(포그라운드): 앱 자체의 라이브 상태를 즉시 새로 읽는다 —
    // 화면이 바로 바뀌고, GlobalController가 위젯도 함께 갱신한다.
    if (message.data['type'] == widgetRefreshType) {
      if (Get.isRegistered<GlobalController>()) {
        Get.find<GlobalController>().refreshAllLiveStatusAfterPush();
      }
      return;
    }

    // 스케줄 푸시(포그라운드): 보고 있던 스케줄 화면이 바로 새 스케줄로 바뀌게 한다.
    // (생일 푸시는 같은 토픽으로 오지만 type이 달라 여기 해당하지 않는다.)
    if (message.data['type'] == 'schedule') {
      final group = Group.fromId(message.data['group'] as String?);
      if (group != null && Get.isRegistered<GlobalController>()) {
        Get.find<GlobalController>().onSchedulePushed(group);
      }
    }

    final notification = message.notification;
    if (notification == null) return;

    final isLive = message.data['type'] == 'live';
    final channelId = isLive ? liveChannelId : scheduleChannelId;
    final channelName = isLive ? '라이브 알림' : '스케줄 알림';
    final channelDesc = isLive
        ? '최애 멤버가 방송을 시작하면 알려드립니다.'
        : '멤버 스케줄이 등록되면 알려드립니다.';
    // 탭 시 이동할 수 있게 알림 데이터(라이브 broadcastId, 스케줄·생일 group 등)를
    // 그대로 payload로 싣는다.
    final payload = message.data.isEmpty ? null : jsonEncode(message.data);

    // 표시 실패를 잡지 않으면 아무도 받지 못해 fatal 크래시로 오분류된다.
    unawaited(
      _localNoti
          .show(
            id: _foregroundNotiId++,
            title: notification.title,
            body: notification.body,
            notificationDetails: NotificationDetails(
              android: AndroidNotificationDetails(
                channelId,
                channelName,
                channelDescription: channelDesc,
                importance: Importance.high,
                priority: Priority.high,
                icon: _smallIcon,
                color: AppColors.projectI,
              ),
            ),
            payload: payload,
          )
          .catchError((Object e, StackTrace st) {
            _reportError(e, st, '포그라운드 알림 표시 실패');
          }),
    );
  }

  /// 백그라운드/종료 상태에서 알림을 탭해 앱이 열렸을 때의 진입 처리.
  void _setupInteraction() {
    // 종료 상태에서 알림 탭으로 콜드 스타트한 경우
    // onError를 붙이지 않으면 실패가 아무에게도 잡히지 않아 fatal로 집계된다.
    FirebaseMessaging.instance
        .getInitialMessage()
        .then((message) {
          if (message != null) _handleRemoteTap(message);
        })
        .catchError((Object e, StackTrace st) {
          _reportError(e, st, '알림 탭 콜드스타트 진입 메시지 조회 실패');
        });
    // 백그라운드(앱은 살아있음)에서 알림 탭한 경우
    FirebaseMessaging.onMessageOpenedApp.listen(_handleRemoteTap);
  }

  /// 포그라운드에서 우리가 띄운 로컬 알림이 트레이에 남아 있다가, 앱이 종료된
  /// 뒤 탭돼 콜드 스타트한 경우. 이 탭은 FCM이 아니라 로컬 알림 플러그인이
  /// 받으므로 [FirebaseMessaging.getInitialMessage]에도, 실행 중에만 불리는
  /// [_onLocalNotificationTap] 콜백에도 오지 않는다 — 직접 물어봐야 한다.
  Future<void> _handleLocalNotificationLaunch() async {
    final details = await _localNoti.getNotificationAppLaunchDetails();
    final response = details?.notificationResponse;
    if (details?.didNotificationLaunchApp != true || response == null) return;
    _onLocalNotificationTap(response);
  }

  void _handleRemoteTap(RemoteMessage message) => handleTapData(message.data);

  void _onLocalNotificationTap(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null || payload.isEmpty) return;
    // 포그라운드 로컬 알림의 payload = 알림 데이터 JSON.
    try {
      final data = jsonDecode(payload);
      if (data is Map<String, dynamic>) handleTapData(data);
    } on FormatException {
      // 예전 버전은 broadcastId 문자열만 실었다.
      _openLive(payload);
    }
  }

  /// 알림 탭 처리: 라이브는 치지직으로, 스케줄·생일은 [pendingTarget]에 넣어
  /// 기본 화면이 해당 그룹의 스케줄 탭·멤버 프로필을 열게 한다.
  @visibleForTesting
  void handleTapData(Map<String, dynamic> data) {
    if (data['type'] == 'live') {
      final id = data['broadcastId'];
      _openLive(id is String ? id : null);
      return;
    }
    final target = NotificationTarget.fromData(data);
    if (target != null) pendingTarget.value = target;
  }

  /// 알림 데이터의 broadcastId는 없거나 비어 있을 수 있다 (라이브 알림에만 존재).
  void _openLive(String? broadcastId) {
    if (broadcastId == null || broadcastId.isEmpty) return;
    unawaited(openChzzkLive(broadcastId));
  }
}
