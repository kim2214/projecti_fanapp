import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:home_widget/home_widget.dart';
import 'package:projecti_fan_app/bindings.dart';
import 'package:projecti_fan_app/controllers/notification_controller.dart';
import 'package:projecti_fan_app/controllers/review_controller.dart';
import 'package:projecti_fan_app/controllers/theme_controller.dart';
import 'package:projecti_fan_app/default_firebase_options.dart';
import 'package:projecti_fan_app/router.dart';
import 'package:projecti_fan_app/services/live_widget_service.dart';
import 'package:projecti_fan_app/theme/app_theme.dart';
import 'package:projecti_fan_app/utils/app_snackbar.dart';

/// 백그라운드/종료 상태에서 FCM 메시지를 받을 때 실행되는 최상위 핸들러.
/// notification 페이로드가 있으면 시스템이 트레이에 자동 표시하므로 표시 처리는
/// 없고, 라이브 알림 또는 위젯 갱신 무음 푸시면 홈스크린 위젯을 서버 집계로 갱신한다.
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  final type = message.data['type'];
  if (type == 'live' || type == NotificationController.widgetRefreshType) {
    await LiveWidgetService.refreshFromServer();
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 세로 고정. 화면들이 세로 기준이라 가로에선 그룹 선택 카드가 로고보다
  // 낮아져 찌그러지는 등 깨진다. 큰 화면(태블릿·폴더블)에선 OS가 무시할 수 있다.
  unawaited(
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]),
  );

  // Android 15(SDK 35)부터 강제되는 edge-to-edge를 모든 버전에서 켠다.
  // (이전 버전과의 호환성을 위해 enableEdgeToEdge()를 호출하라는 권장사항 대응)
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));

  // google-services Gradle 플러그인을 적용하면서 네이티브(FirebaseInitProvider)가
  // 기본 앱을 자동 생성한다. 그 상태에서 옵션으로 다시 초기화하면 [core/duplicate-app]이
  // 발생하므로, 이미 초기화돼 있으면 무시하고 기존 앱을 재사용한다.
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.android);
  } on FirebaseException catch (e) {
    if (e.code != 'duplicate-app') rethrow;
  }
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  // 홈스크린 위젯 주기 갱신(네이티브 onUpdate)이 오래된 데이터를 보면 이 콜백으로
  // 서버 집계를 다시 읽게 한다. Android 전용이라 그 외 플랫폼은 등록하지 않는다.
  if (!kIsWeb && Platform.isAndroid) {
    unawaited(
      HomeWidget.registerInteractivityCallback(
        LiveWidgetService.backgroundCallback,
      ),
    );
  }

  // Crashlytics: 디버그 빌드의 크래시는 수집하지 않아 리포트 오염을 막는다.
  final crashlytics = FirebaseCrashlytics.instance;
  await crashlytics.setCrashlyticsCollectionEnabled(!kDebugMode);

  // Flutter 프레임워크 에러와 그 밖의 비동기 에러를 모두 Crashlytics로 전달.
  //
  // 단, 이미지 로딩 실패는 fatal이 아니다. 네트워크가 끊기거나 느리면
  // extended_image가 `StateError('Failed to load <url>.')`를 던지는데, 앱은 죽지
  // 않고 위젯의 loadStateChanged가 대체 UI를 그린다(schedule_detail 등). Flutter도
  // 이 경로를 silent로 표시한다("could be a network error or whatnot",
  // image_provider.dart의 resolve 에러 처리). 이걸 fatal로 올리면 크래시프리 지표가
  // 망가지고 진짜 크래시가 묻히므로 non-fatal로만 기록한다.
  FlutterError.onError = (details) {
    if (details.library == 'image resource service') {
      crashlytics.recordFlutterError(details, fatal: false);
      return;
    }
    crashlytics.recordFlutterFatalError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    crashlytics.recordError(error, stack, fatal: true);
    return true;
  };

  // 테마 모드를 첫 빌드 전에 선로딩 (플래시 방지)
  final themeController = ThemeController();
  await themeController.load();
  Get.put(themeController, permanent: true);

  // 푸시 알림 컨트롤러는 즉시 등록하되, 초기화(FCM 권한 요청·토픽 구독 등
  // 네트워크 작업 포함)는 await하지 않는다. await하면 첫 프레임 전까지 runApp이
  // 막혀 시작 시 검정화면 + ANR("응답 없음")이 발생한다.
  final notificationController = NotificationController();
  Get.put(notificationController, permanent: true);

  // 인앱 리뷰: 실행 횟수·요청 간격을 판정해 적절한 순간에만 스토어 리뷰를 요청한다.
  final reviewController = ReviewController();
  Get.put(reviewController, permanent: true);

  // 화면용 컨트롤러(lazy) 등록. 라우트 빌더 안에서 부르면 재빌드마다 다시 호출된다.
  BindingClass().dependencies();

  runApp(const MyApp());

  // 이번 실행을 누적 실행 횟수에 반영 (fire-and-forget — 첫 프레임을 막지 않는다).
  // init()과 마찬가지로 실패를 직접 잡아 fatal 오분류를 막는다.
  unawaited(
    reviewController.registerAppLaunch().catchError((Object e, StackTrace st) {
      crashlytics.recordError(
        e,
        st,
        reason: '앱 실행 횟수 기록(registerAppLaunch) 실패',
        fatal: false,
      );
    }),
  );

  // 첫 프레임을 그린 뒤 백그라운드로 알림 초기화 진행.
  // fire-and-forget이라 실패가 조용히 묻히거나 PlatformDispatcher를 통해 fatal
  // 크래시로 오분류되지 않도록, 여기서 직접 잡아 non-fatal로 기록한다.
  unawaited(
    notificationController.init().catchError((Object e, StackTrace st) {
      crashlytics.recordError(
        e,
        st,
        reason: '알림 초기화(NotificationController.init) 실패',
        fatal: false,
      );
    }),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    final themeController = Get.find<ThemeController>();
    return Obx(
      () => MaterialApp.router(
        routerConfig: router,
        scaffoldMessengerKey: scaffoldMessengerKey,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: themeController.themeMode.value,
        // edge-to-edge에서 시스템바를 투명 처리하고 아이콘 명암을 테마에 맞춘다.
        // 색상 setter(deprecated) 대신 transparent + 아이콘 brightness만 지정.
        builder: (context, child) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final iconBrightness = isDark ? Brightness.light : Brightness.dark;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: iconBrightness,
              statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarIconBrightness: iconBrightness,
              systemNavigationBarDividerColor: Colors.transparent,
            ),
            child: child!,
          );
        },
      ),
    );
  }
}
