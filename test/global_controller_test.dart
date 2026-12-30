// GlobalController의 순수 파생 로직(필터/정렬/인덱스 페어링) 단위 테스트.
// Firebase/네트워크 없이 RxList에 값을 주입하고 getter 결과만 검증한다.
// (_fireStore는 late final이라 Firestore 호출 전까지 초기화되지 않으므로,
//  컨트롤러를 Firebase 초기화 없이 생성할 수 있다.)

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projecti_fan_app/model/member_catalog.dart';
import 'package:projecti_fan_app/controllers/global_controller.dart';
import 'package:projecti_fan_app/model/live_check_model.dart';
import 'package:projecti_fan_app/model/live_session_model.dart';
import 'package:projecti_fan_app/model/schedule_model.dart';
import 'package:projecti_fan_app/model/streamer_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:projecti_fan_app/model/group.dart';

LiveCheckModel _live({String status = 'CLOSE', int? viewers}) =>
    LiveCheckModel(status: status, concurrentUserCount: viewers);

StreamerModel _streamer({String? birthday}) => StreamerModel(
  name: null,
  profileName: null,
  youtube: null,
  chzzk: null,
  twitter: null,
  birthday: birthday,
);

void main() {
  // honeyz 활동 멤버: [허니츄러스, 아야, 디디디용, 오화요] (4명, 담유이는 졸업)
  // acaxiaMembers: [포포포포, 비올레타 모네, 블레어 로즈, 하시요, 류시호] (5명)

  // SharedPreferences 목(setMockInitialValues) 사용을 위해 필요.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('selectGroup / restoreSelectedGroup (마지막 선택 그룹 영속화)', () {
    test('selectGroup은 즉시 반영 + 저장, 다음 실행(restore)에서 복원', () async {
      SharedPreferences.setMockInitialValues({});
      final c = GlobalController();
      await c.selectGroup(Group.acaxia);
      expect(c.selectedGroup.value, Group.acaxia);

      final next = GlobalController(); // 다음 실행을 흉내
      expect(await next.restoreSelectedGroup(), Group.acaxia);
      expect(next.selectedGroup.value, Group.acaxia);
    });

    test('저장값이 없으면(첫 실행) null — 그룹 선택 화면으로', () async {
      SharedPreferences.setMockInitialValues({});
      final c = GlobalController();
      expect(await c.restoreSelectedGroup(), isNull);
      expect(c.selectedGroup.value, isNull);
    });

    test('저장값이 유효한 그룹이 아니면 복원하지 않고 null', () async {
      SharedPreferences.setMockInitialValues({'selected_group': 'oldgroup'});
      final c = GlobalController();
      expect(await c.restoreSelectedGroup(), isNull);
      expect(c.selectedGroup.value, isNull);
    });
  });

  group('liveMembersAcrossGroups', () {
    test('isLive(OPEN)인 멤버만 포함하고 시청자 수 내림차순 정렬', () {
      final c = GlobalController();
      // 맵에 없는 멤버 = 비방송. OPEN인 멤버만 넣는다.
      c.liveStatusOf(Group.honeyz).value = {
        'honeychurros': _live(status: 'OPEN', viewers: 100),
        'ddddragon': _live(status: 'OPEN', viewers: 500),
      };
      c.liveStatusOf(Group.acaxia).value = {
        'popopopo': _live(status: 'OPEN', viewers: 300),
      };

      final result = c.liveMembersAcrossGroups;

      expect(result.map((e) => e.memberName).toList(), [
        '디디디용',
        '포포포포',
        '허니츄러스',
      ]);
      expect(result.first.group, Group.honeyz);
      expect(result[1].group, Group.acaxia);
    });

    test('폴링 전(빈 맵)이면 빈 목록 — 크래시 없음', () {
      final c = GlobalController();
      expect(c.liveMembersAcrossGroups, isEmpty);
    });

    test('일부 멤버만 상태가 있어도 key로 안전하게 매칭', () {
      final c = GlobalController();
      c.liveStatusOf(Group.honeyz).value = {
        'honeychurros': _live(status: 'OPEN', viewers: 10),
        'ayauke': _live(status: 'OPEN', viewers: 20),
      };

      final result = c.liveMembersAcrossGroups;
      expect(result.map((e) => e.memberName).toList(), ['아야', '허니츄러스']);
    });

    test('CLOSE 상태가 섞여 있어도 OPEN만 포함', () {
      final c = GlobalController();
      c.liveStatusOf(Group.honeyz).value = {
        'honeychurros': _live(status: 'CLOSE'),
        'ayauke': _live(status: 'OPEN', viewers: 50),
      };

      final result = c.liveMembersAcrossGroups;
      expect(result.map((e) => e.memberName).toList(), ['아야']);
    });

    test('concurrentUserCount가 null이면 0으로 취급되어 뒤로 정렬', () {
      final c = GlobalController();
      c.liveStatusOf(Group.honeyz).value = {
        'honeychurros': _live(status: 'OPEN', viewers: null),
        'ayauke': _live(status: 'OPEN', viewers: 50),
      };

      final result = c.liveMembersAcrossGroups;
      expect(result.map((e) => e.memberName).toList(), ['아야', '허니츄러스']);
    });
  });

  group('liveStatusFromAggregate', () {
    test('key로 매칭해 상태를 파싱하고, 문서에 없는 멤버는 맵에서 제외', () {
      final c = GlobalController();
      // honeyz 5명 중 디디디용만 방송 중
      final members = <String, dynamic>{
        'ddddragon': {
          'status': 'OPEN',
          'liveTitle': '방송 제목',
          'concurrentUserCount': 1234,
          'liveCategoryValue': 'Just Chatting',
          'openDate': '2026-07-18 20:00:00',
        },
      };

      final result = c.liveStatusFromAggregate(Group.honeyz, members);

      // 문서에 있는 멤버만 맵에 들어간다 (없음 = 소비 측에서 비방송 처리)
      expect(result.length, 1);
      expect(result['ddddragon']!.isLive, isTrue);
      expect(result['ddddragon']!.liveTitle, '방송 제목');
      expect(result['ddddragon']!.concurrentUserCount, 1234);
      expect(result['ddddragon']!.liveCategoryValue, 'Just Chatting');
      expect(result['honeychurros'], isNull);
    });

    test('concurrentUserCount가 num(double)로 와도 int로 변환된다', () {
      final c = GlobalController();
      final members = <String, dynamic>{
        'ayauke': {'status': 'OPEN', 'concurrentUserCount': 500.0},
      };

      final result = c.liveStatusFromAggregate(Group.honeyz, members);
      expect(result['ayauke']!.concurrentUserCount, 500);
    });

    test('빈 맵이면 빈 결과', () {
      final c = GlobalController();
      final result = c.liveStatusFromAggregate(Group.acaxia, const {});
      expect(result, isEmpty);
    });

    test('다른 그룹의 멤버 key는 무시된다', () {
      final c = GlobalController();
      // honeyz 그룹 변환에 acaxia 멤버(popopopo)를 넣어도 결과에 없어야 한다.
      final members = <String, dynamic>{
        'popopopo': {'status': 'OPEN'},
      };
      final result = c.liveStatusFromAggregate(Group.honeyz, members);
      expect(result, isEmpty);
    });
  });

  group('liveCachesFromAggregate (빈 집계 폴백 판정)', () {
    test('빈 members면 null — 캐시를 {}로 덮지 않고 직접 폴링으로 폴백', () {
      final c = GlobalController();
      // 홈은 "빈 맵 = 로딩 중"으로 그리므로, 빈 집계를 성공으로 취급하면
      // 폴백이 막혀 스피너가 영영 사라지지 않는다 (회귀 방지).
      expect(c.liveCachesFromAggregate(const {}), isNull);
    });

    test('한 그룹만 채워진 members도 null — 나머지 그룹이 영구 스피너가 되지 않게', () {
      final c = GlobalController();
      final members = <String, dynamic>{
        'ddddragon': {'status': 'OPEN'},
      };
      expect(c.liveCachesFromAggregate(members), isNull);
    });

    test('모든 그룹이 있으면 그룹별 캐시를 반환', () {
      final c = GlobalController();
      final members = <String, dynamic>{
        'ddddragon': {'status': 'OPEN', 'concurrentUserCount': 10},
        'popopopo': {'status': 'CLOSE'},
        'ziyu': {'status': 'CLOSE'},
      };

      final caches = c.liveCachesFromAggregate(members)!;
      expect(caches[Group.honeyz]!['ddddragon']!.isLive, isTrue);
      expect(caches[Group.acaxia]!['popopopo']!.isLive, isFalse);
      expect(caches[Group.lymslt]!['ziyu']!.isLive, isFalse);
    });

    test('새 그룹이 서버 집계에 아직 없으면 null — 직접 폴링으로 폴백', () {
      // functions 배포 전의 집계에는 새 그룹 멤버가 없다.
      final c = GlobalController();
      final members = <String, dynamic>{
        'ddddragon': {'status': 'OPEN'},
        'popopopo': {'status': 'CLOSE'},
      };
      expect(c.liveCachesFromAggregate(members), isNull);
    });
  });

  group('mergeDirectPoll (직접 폴링 실패 처리)', () {
    final members = MemberCatalog.of(Group.honeyz);
    final now = DateTime.utc(2026, 10, 29, 12);
    // 모든 멤버를 방금 확인한 상태 (직전 값 유지 대상)
    final fresh = {for (final m in members) m.key: now};

    ({Map<String, LiveCheckModel> statuses, bool allFailed}) merge(
      List<LiveCheckModel?> results,
      Map<String, LiveCheckModel> previous, {
      Map<String, DateTime>? observedAt,
    }) => GlobalController.mergeDirectPoll(
      members,
      results,
      previous,
      observedAt: observedAt ?? fresh,
      now: now,
    );

    test('성공한 멤버는 새 값, 실패한 멤버는 직전 값 유지', () {
      // 일시 오류로 방송 중인 멤버가 목록에서 사라졌다 나타나지 않게 한다.
      final previous = {'ayauke': _live(status: 'OPEN', viewers: 50)};
      final results = <LiveCheckModel?>[
        _live(status: 'OPEN', viewers: 10), // honeychurros
        null, // ayauke 실패
        null, // ddddragon 실패 (직전 값 없음)
        _live(),
      ];

      final merged = merge(results, previous);
      expect(merged.allFailed, isFalse);
      expect(merged.statuses['honeychurros']!.isLive, isTrue);
      expect(merged.statuses['ayauke']!.concurrentUserCount, 50);
      // 실패했고 직전 값도 없으면 CLOSE — 맵이 비지 않아 로딩 스피너를 벗어난다.
      expect(merged.statuses['ddddragon']!.isLive, isFalse);
      expect(merged.statuses.length, members.length);
    });

    test('전원 실패면 allFailed — 직전 캐시가 그대로 남는다', () {
      final previous = {for (final m in members) m.key: _live()}
        ..['ddddragon'] = _live(status: 'OPEN', viewers: 7);

      final merged = merge(
        List<LiveCheckModel?>.filled(members.length, null),
        previous,
      );
      expect(merged.allFailed, isTrue);
      expect(merged.statuses['ddddragon']!.isLive, isTrue);
    });

    test('첫 폴링부터 전원 실패면 전원 CLOSE + allFailed (확인 불가 표시용)', () {
      final merged = merge(
        List<LiveCheckModel?>.filled(members.length, null),
        {},
      );
      expect(merged.allFailed, isTrue);
      expect(merged.statuses.values.every((s) => !s.isLive), isTrue);
      expect(merged.statuses.length, members.length);
    });

    test('하나라도 성공하면 allFailed가 아니다', () {
      final results = List<LiveCheckModel?>.filled(members.length, null);
      results[0] = _live();
      expect(merge(results, {}).allFailed, isFalse);
    });

    test('마지막 확인이 오래된 멤버의 직전 값은 CLOSE로 만료', () {
      // 한 멤버만 계속 실패하면 끝난 방송이 "방송 중"으로 남지 않게 한다.
      final previous = {
        'ayauke': _live(status: 'OPEN', viewers: 50),
        'ddddragon': _live(status: 'OPEN', viewers: 7),
      };
      final results = List<LiveCheckModel?>.filled(members.length, null);
      results[0] = _live(); // 하나는 성공 (전원 실패와 무관하게 만료되는지)

      final merged = merge(
        results,
        previous,
        observedAt: {
          ...fresh,
          // 기준(5분)과 같으면 유지, 넘으면 만료
          'ayauke': now.subtract(GlobalController.serverStatusMaxAge),
          'ddddragon': now.subtract(
            GlobalController.serverStatusMaxAge + const Duration(seconds: 1),
          ),
        },
      );
      expect(merged.statuses['ayauke']!.isLive, isTrue);
      expect(merged.statuses['ddddragon']!.isLive, isFalse);
    });

    test('확인 시각 기록이 없는 직전 값은 믿지 않는다', () {
      final merged = merge(List<LiveCheckModel?>.filled(members.length, null), {
        'ddddragon': _live(status: 'OPEN', viewers: 7),
      }, observedAt: {});
      expect(merged.allFailed, isTrue);
      expect(merged.statuses['ddddragon']!.isLive, isFalse);
    });
  });

  group('로드 실패 상태 초기값', () {
    test('liveUnavailableGroups·scheduleStatus는 비어 있다 (관측 전)', () {
      final c = GlobalController();
      expect(c.liveUnavailableGroups, isEmpty);
      expect(c.scheduleStatus, isEmpty);
    });
  });

  group('lastSessionsFromAggregate / endedTodaySessions (오늘 방송했어요)', () {
    final now = DateTime(2026, 8, 28, 22, 0);
    Timestamp ts(DateTime d) => Timestamp.fromDate(d);

    test('집계 lastSessions를 모델 맵으로 변환하고, 없거나 형식이 다르면 빈 맵', () {
      final parsed = GlobalController.lastSessionsFromAggregate({
        'ddddragon': {
          'liveTitle': '제목',
          'startedAt': ts(DateTime(2026, 8, 28, 18, 0)),
          'endedAt': ts(DateTime(2026, 8, 28, 21, 0)),
        },
        'weird': 'not-a-map',
      });
      expect(parsed.keys, ['ddddragon']);
      expect(parsed['ddddragon']!.durationLabel, '3시간 0분');

      expect(GlobalController.lastSessionsFromAggregate(null), isEmpty);
      expect(GlobalController.lastSessionsFromAggregate('x'), isEmpty);
    });

    test('오늘 끝난 방송만, 종료 최신순으로, 다시 방송 중인 멤버는 제외', () {
      final c = GlobalController();
      c.lastSessions.value = {
        // 오늘 21:00 종료 → 포함
        'hasiyo': LiveSessionModel(endedAt: DateTime(2026, 8, 28, 21, 0)),
        // 오늘 15:00 종료 → 포함 (hasiyo보다 뒤)
        'violetaMone': LiveSessionModel(endedAt: DateTime(2026, 8, 28, 15, 0)),
        // 어제 종료 → 제외
        'ryushiho': LiveSessionModel(endedAt: DateTime(2026, 8, 27, 23, 50)),
        // 오늘 종료했지만 지금 다시 방송 중 → 제외 (지금 방송 중 카드가 담당)
        'popopopo': LiveSessionModel(endedAt: DateTime(2026, 8, 28, 12, 0)),
        // 다른 그룹 → acaxia 결과에 없어야 함
        'honeychurros': LiveSessionModel(endedAt: DateTime(2026, 8, 28, 20, 0)),
        // 종료 시각 없음 → 제외
        'blaireRose': LiveSessionModel(),
      };
      c.liveStatusOf(Group.acaxia).value = {
        'popopopo': LiveCheckModel(status: 'OPEN'),
      };

      final result = c.endedTodaySessions(Group.acaxia, now: now);
      expect(result.map((e) => e.member.name).toList(), ['하시요', '비올레타 모네']);
    });

    test('기록이 없으면 빈 목록 — 구버전 서버/신규 배포 직후', () {
      final c = GlobalController();
      expect(c.endedTodaySessions(Group.acaxia, now: now), isEmpty);
    });
  });

  group('scheduleImageUrlsOf', () {
    test('문서가 없는 멤버가 있어도 카탈로그와 길이·순서가 일치한다', () {
      final c = GlobalController();
      // honeyz 4명 중 아야(1번)·오화요(3번)만 스케줄 문서가 있다.
      c.schedulesOf(Group.honeyz).value = {
        'ayauke': ScheduleModel(scheduleURL: 'https://example.com/aya.png'),
        'ohwayo': ScheduleModel(scheduleURL: 'https://example.com/ohwayo.png'),
      };

      final urls = c.scheduleImageUrlsOf(Group.honeyz);

      // 앞의 멤버가 빠져도 뒤 멤버들이 밀리지 않아야 한다.
      expect(urls.length, MemberCatalog.of(Group.honeyz).length);
      expect(urls, [
        '',
        'https://example.com/aya.png',
        '',
        'https://example.com/ohwayo.png',
      ]);
    });

    test('scheduleURL이 null이면 빈 문자열 (미등록으로 표시)', () {
      final c = GlobalController();
      c.schedulesOf(Group.honeyz).value = {
        'honeychurros': ScheduleModel(scheduleURL: null),
      };

      expect(c.scheduleImageUrlsOf(Group.honeyz).first, '');
    });

    test('로드 전(빈 캐시)이면 전원 빈 문자열 — 크래시 없음', () {
      final c = GlobalController();
      final urls = c.scheduleImageUrlsOf(Group.acaxia);

      expect(urls.length, MemberCatalog.of(Group.acaxia).length);
      expect(urls.every((u) => u.isEmpty), isTrue);
    });

    test('다른 그룹의 멤버 key는 무시된다', () {
      final c = GlobalController();
      // honeyz 캐시에 acaxia 멤버 key를 넣어도 honeyz 결과에 새어들면 안 된다.
      c.schedulesOf(Group.honeyz).value = {
        'popopopo': ScheduleModel(scheduleURL: 'https://example.com/popo.png'),
      };

      expect(
        c.scheduleImageUrlsOf(Group.honeyz).every((u) => u.isEmpty),
        isTrue,
      );
    });
  });

  group('upcomingBirthdays', () {
    test('생일 미설정 멤버는 제외하고, 설정된 멤버만 반환', () {
      final c = GlobalController();
      // key로 매칭: 오화요만 생일 설정
      c.streamersOf(Group.honeyz).value = {
        'ohwayo': _streamer(birthday: '06-15'),
      };

      final result = c.upcomingBirthdays(Group.honeyz);
      expect(result.length, 1);
      expect(result.first.memberName, '오화요');
      // 카드를 누르면 이 값으로 프로필을 연다.
      expect(result.first.group, Group.honeyz);
      expect(result.first.memberKey, 'ohwayo');
      expect(result.first.assetPath, 'assets/honeyz/ohwayo_profile.webp');
      expect(result.first.dateLabel, '6월 15일');
    });

    test('남은 일수 오름차순으로 정렬된다', () {
      final c = GlobalController();
      c.streamersOf(Group.honeyz).value = {
        'honeychurros': _streamer(birthday: '01-01'),
        'ayauke': _streamer(birthday: '12-31'),
        'ddddragon': _streamer(birthday: '06-15'),
      };

      final result = c.upcomingBirthdays(Group.honeyz);
      // 정확한 일수는 오늘 날짜에 따라 다르지만, 정렬 순서는 항상 비내림차순이어야 한다.
      for (var i = 0; i + 1 < result.length; i++) {
        expect(result[i].daysUntil <= result[i + 1].daysUntil, isTrue);
      }
    });

    test('스트리머 데이터가 없으면 빈 목록', () {
      final c = GlobalController();
      expect(c.upcomingBirthdays(Group.honeyz), isEmpty);
    });
  });

  group('pushServiceDown (푸시 발송 중단 표시)', () {
    test('초기값은 false — 아직 관측 전이므로 중단이라고 단정하지 않는다', () {
      // 앱을 켜자마자 알림 설정에 "발송 중단" 배너가 뜨면 안 된다.
      expect(GlobalController().pushServiceDown.value, isFalse);
    });
  });

  group('hasRecentObservation (위젯에 쓰기 전 그룹별 최근 확인 여부)', () {
    final now = DateTime.utc(2026, 11, 30, 3);
    final members = MemberCatalog.of(Group.acaxia);

    test('한 명이라도 최근에 확인했으면 true', () {
      // 한 멤버만 계속 실패해도 그룹 자체는 방금 조회한 것이다.
      expect(
        GlobalController.hasRecentObservation(members, {
          members.first.key: now,
        }, now),
        isTrue,
      );
    });

    test('확인 기록이 없거나 전부 오래됐으면 false', () {
      // 한 그룹만 직접 폴링했을 때의 다른 그룹 — 위젯에 합쳐 쓰면 안 된다.
      expect(GlobalController.hasRecentObservation(members, {}, now), isFalse);
      final old = now.subtract(
        GlobalController.serverStatusMaxAge + const Duration(seconds: 1),
      );
      expect(
        GlobalController.hasRecentObservation(members, {
          for (final m in members) m.key: old,
        }, now),
        isFalse,
      );
    });
  });

  group('isServerBackingOff (429 백오프는 서버 중단이 아님)', () {
    final now = DateTime.utc(2026, 11, 19, 3);
    int msFromNow(Duration d) => now.add(d).millisecondsSinceEpoch;

    test('백오프 중이면 true', () {
      expect(
        GlobalController.isServerBackingOff(
          msFromNow(const Duration(minutes: 4)),
          now,
        ),
        isTrue,
      );
    });

    test('백오프가 끝난 직후에도 첫 폴링이 쓸 때까지는 true', () {
      expect(
        GlobalController.isServerBackingOff(
          msFromNow(const Duration(minutes: -4)),
          now,
        ),
        isTrue,
      );
    });

    test('백오프가 끝나고도 한참 갱신이 없으면 false (서버 중단)', () {
      expect(
        GlobalController.isServerBackingOff(
          msFromNow(const Duration(minutes: -6)),
          now,
        ),
        isFalse,
      );
    });

    test('필드가 없거나 숫자가 아니면 false', () {
      expect(GlobalController.isServerBackingOff(null, now), isFalse);
      expect(GlobalController.isServerBackingOff('soon', now), isFalse);
    });
  });

  group('isStreamerStale (프로필 재조회 판정)', () {
    final now = DateTime(2026, 11, 19, 12);

    test('읽은 적이 없으면 다시 읽는다', () {
      expect(GlobalController.isStreamerStale(null, now), isTrue);
    });

    test('streamerMaxAge 이내면 캐시를 그대로 쓰고, 넘기면 다시 읽는다', () {
      final loadedAt = now.subtract(GlobalController.streamerMaxAge);
      expect(GlobalController.isStreamerStale(loadedAt, now), isFalse);
      expect(
        GlobalController.isStreamerStale(
          loadedAt.subtract(const Duration(seconds: 1)),
          now,
        ),
        isTrue,
      );
    });
  });

  group('isScheduleStale (스케줄 재조회 판정)', () {
    final now = DateTime(2026, 11, 19, 12);

    test('읽은 적이 없으면 오래된 것으로 본다', () {
      expect(GlobalController.isScheduleStale(null, now), isTrue);
    });

    test('scheduleMaxAge 이내면 캐시를 그대로 쓴다', () {
      final loadedAt = now.subtract(GlobalController.scheduleMaxAge);
      expect(GlobalController.isScheduleStale(loadedAt, now), isFalse);
    });

    test('scheduleMaxAge를 넘기면 다시 읽는다', () {
      final loadedAt = now
          .subtract(GlobalController.scheduleMaxAge)
          .subtract(const Duration(seconds: 1));
      expect(GlobalController.isScheduleStale(loadedAt, now), isTrue);
    });
  });

  group('isAggregateStale (서버 집계 폴백 판정)', () {
    // 기준 시각을 고정해 결정적으로 검증한다.
    final now = DateTime(2026, 7, 20, 12, 0, 0);
    const maxAge = Duration(minutes: 5);

    Timestamp ago(Duration d) => Timestamp.fromDate(now.subtract(d));

    test('maxAge 이내면 신선함 → stale 아님(false)', () {
      expect(
        GlobalController.isAggregateStale(
          ago(const Duration(minutes: 1)),
          now,
          maxAge,
        ),
        isFalse,
      );
    });

    test('경계값(정확히 maxAge)은 초과가 아니므로 stale 아님(false)', () {
      expect(
        GlobalController.isAggregateStale(
          ago(const Duration(minutes: 5)),
          now,
          maxAge,
        ),
        isFalse,
      );
    });

    test('maxAge를 초과하면 stale(true) → 직접 폴링 폴백', () {
      expect(
        GlobalController.isAggregateStale(
          ago(const Duration(minutes: 5, seconds: 1)),
          now,
          maxAge,
        ),
        isTrue,
      );
    });

    test('미래 시각(음수 차이)은 stale 아님(false)', () {
      expect(
        GlobalController.isAggregateStale(
          Timestamp.fromDate(now.add(const Duration(minutes: 10))),
          now,
          maxAge,
        ),
        isFalse,
      );
    });

    test('updatedAt이 null이면 stale 아님(false) — 현재 정책상 데이터 사용', () {
      expect(GlobalController.isAggregateStale(null, now, maxAge), isFalse);
    });

    test('updatedAt이 Timestamp가 아니면(형식 오류) stale 아님(false)', () {
      // 서버가 문자열 등 예상 밖 형식을 써도 크래시 없이 데이터 사용 경로로 간다.
      expect(
        GlobalController.isAggregateStale('2026-07-20', now, maxAge),
        isFalse,
      );
      expect(GlobalController.isAggregateStale(12345, now, maxAge), isFalse);
    });
  });
}
