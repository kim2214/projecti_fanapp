// YouTubeController의 멤버 선택 폴백/채널 URL 파생 로직 단위 테스트.
// GlobalController·YouTubeService를 생성자로 주입해 Get 레지스트리·네트워크 없이 검증한다.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:projecti_fan_app/model/member_catalog.dart';
import 'package:projecti_fan_app/controllers/global_controller.dart';
import 'package:projecti_fan_app/controllers/youtube_controller.dart';
import 'package:projecti_fan_app/model/youtube_video_model.dart';
import 'package:projecti_fan_app/services/youtube_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:projecti_fan_app/model/group.dart';

/// 채널별 응답을 테스트가 직접 완료시키는 가짜 서비스.
class _FakeYouTubeService implements YouTubeService {
  final Map<String, Completer<List<YouTubeVideoModel>>> pending = {};

  @override
  Future<List<YouTubeVideoModel>> getChannelVideos({
    required String channelId,
    Duration? timeout,
    int retries = 2,
  }) {
    final completer = Completer<List<YouTubeVideoModel>>();
    pending[channelId] = completer;
    return completer.future;
  }
}

List<YouTubeVideoModel> _videos(String prefix) => [
  YouTubeVideoModel(videoId: '${prefix}_1', title: '$prefix 영상'),
];

void main() {
  YouTubeController controllerForGroup(Group group) {
    final global = GlobalController();
    global.selectedGroup.value = group;
    return YouTubeController(globalController: global);
  }

  group('effectiveSelectedMemberKey', () {
    test('선택 미설정이면 그룹의 첫 번째 멤버', () {
      final c = controllerForGroup(Group.honeyz);
      expect(c.effectiveSelectedMemberKey, 'honeychurros');
    });

    test('현재 그룹에 없는 키가 선택돼 있으면 첫 번째 멤버로 폴백', () {
      final c = controllerForGroup(Group.honeyz);
      c.selectedMemberKey.value = 'nonexistent';
      expect(c.effectiveSelectedMemberKey, 'honeychurros');
    });

    test('유효한 키가 선택돼 있으면 그 키를 유지', () {
      final c = controllerForGroup(Group.honeyz);
      c.selectedMemberKey.value = 'ddddragon';
      expect(c.effectiveSelectedMemberKey, 'ddddragon');
    });
  });

  group('currentChannelUrl', () {
    test('선택된 멤버의 채널 영상 URL을 만든다', () {
      final c = controllerForGroup(Group.honeyz);
      // 허니츄러스 채널 ID 기반
      expect(
        c.currentChannelUrl,
        'https://www.youtube.com/channel/UCkQFRBUPh5mcF1kca4f_DvQ/videos',
      );
    });

    test('acaxia 그룹의 첫 멤버 채널 URL', () {
      final c = controllerForGroup(Group.acaxia);
      // 포포포포 채널 ID 기반
      expect(
        c.currentChannelUrl,
        'https://www.youtube.com/channel/UCXE5gQZ5WIbtT6FJtG2g5ag/videos',
      );
    });
  });

  group('loadVideos 멤버 전환', () {
    // honeyz 첫 멤버(허니츄러스)와 다른 멤버(디디디용)의 채널 ID
    final firstChannel = MemberCatalog.of(Group.honeyz).first.youtubeChannelId;
    final ddddragon = MemberCatalog.of(
      Group.honeyz,
    ).firstWhere((m) => m.key == 'ddddragon');

    late _FakeYouTubeService service;
    late YouTubeController c;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      service = _FakeYouTubeService();
      final global = GlobalController();
      global.selectedGroup.value = Group.honeyz;
      c = YouTubeController(globalController: global, service: service);
    });

    Future<void> loadFirstMember() async {
      final load = c.loadVideos();
      await pumpEventQueue(); // 캐시 복원 대기(await) 뒤에 요청이 나간다
      service.pending[firstChannel]!.complete(_videos('first'));
      await load;
      expect(c.videoList.single.videoId, 'first_1');
    }

    test('캐시 없는 멤버로 바꾸면 이전 멤버 목록을 비우고 로딩을 표시', () async {
      await loadFirstMember();

      final load = c.selectMember(ddddragon.key);
      await pumpEventQueue();
      expect(c.videoList, isEmpty);
      expect(c.isLoading.value, isTrue);

      service.pending[ddddragon.youtubeChannelId]!.complete(
        _videos('ddddragon'),
      );
      await load;
      expect(c.videoList.single.videoId, 'ddddragon_1');
      expect(c.isLoading.value, isFalse);
    });

    test('영상이 없는 채널은 에러가 아니라 빈 채널로 표시하고, 다시 로드하면 풀린다', () async {
      await loadFirstMember();
      expect(c.isChannelEmpty.value, isFalse);

      final load = c.selectMember(ddddragon.key);
      await pumpEventQueue();
      expect(c.isChannelEmpty.value, isFalse); // 로딩 중
      service.pending[ddddragon.youtubeChannelId]!.complete([]);
      await load;

      expect(c.videoList, isEmpty);
      expect(c.hasError.value, isFalse);
      expect(c.isChannelEmpty.value, isTrue);

      // 빈 결과는 캐시하지 않으므로 다시 조회하고, 그동안은 빈 채널 표시를 내린다.
      final reload = c.refresh();
      await pumpEventQueue();
      expect(c.isChannelEmpty.value, isFalse);
      service.pending[ddddragon.youtubeChannelId]!.complete(
        _videos('ddddragon'),
      );
      await reload;
      expect(c.videoList.single.videoId, 'ddddragon_1');
      expect(c.isChannelEmpty.value, isFalse);
    });

    test('새 멤버 조회가 실패하면 이전 목록 없이 에러 상태', () async {
      await loadFirstMember();

      final load = c.selectMember(ddddragon.key);
      await pumpEventQueue();
      service.pending[ddddragon.youtubeChannelId]!.completeError(
        YouTubeServiceException('실패'),
      );
      await load;

      expect(c.videoList, isEmpty);
      expect(c.hasError.value, isTrue);
      expect(c.errorMessage.value, YouTubeController.fetchFailedMessage);
    });

    test('늦게 도착한 이전 멤버 응답은 새 멤버의 목록·로딩을 건드리지 않음', () async {
      final firstLoad = c.loadVideos();
      await pumpEventQueue();
      final secondLoad = c.selectMember(ddddragon.key);
      await pumpEventQueue();

      service.pending[firstChannel]!.complete(_videos('first'));
      await firstLoad;
      expect(c.videoList, isEmpty);
      expect(c.isLoading.value, isTrue);

      service.pending[ddddragon.youtubeChannelId]!.complete(
        _videos('ddddragon'),
      );
      await secondLoad;
      expect(c.videoList.single.videoId, 'ddddragon_1');
      expect(c.isLoading.value, isFalse);
    });
  });

  group('loadGroupLatestVideos 그룹 전환', () {
    late _FakeYouTubeService service;
    late GlobalController global;
    late YouTubeController c;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      service = _FakeYouTubeService();
      global = GlobalController();
      global.selectedGroup.value = Group.honeyz;
      c = YouTubeController(globalController: global, service: service);
    });

    void completeAll(List<String> channelIds, String prefix) {
      for (final id in channelIds) {
        service.pending[id]!.complete(_videos('$prefix$id'));
      }
    }

    final honeyzChannels = [
      for (final m in MemberCatalog.of(Group.honeyz)) m.youtubeChannelId,
    ];
    final acaxiaChannels = [
      for (final m in MemberCatalog.of(Group.acaxia)) m.youtubeChannelId,
    ];

    test('캐시 없는 그룹으로 바꾸면 이전 그룹 영상을 비우고 스켈레톤 유지', () async {
      final honeyzLoad = c.loadGroupLatestVideos();
      await pumpEventQueue();
      completeAll(honeyzChannels, 'h');
      await honeyzLoad;
      expect(c.groupLatestVideos, isNotEmpty);

      global.selectedGroup.value = Group.acaxia;
      final acaxiaLoad = c.loadGroupLatestVideos();
      await pumpEventQueue();
      expect(c.groupLatestVideos, isEmpty);
      expect(c.isGroupVideosLoading.value, isTrue);

      completeAll(acaxiaChannels, 'a');
      await acaxiaLoad;
      expect(c.groupLatestVideos.first.videoId, startsWith('a'));
      expect(c.isGroupVideosLoading.value, isFalse);
    });

    test('늦게 끝난 이전 그룹 조회는 새 그룹 스켈레톤을 끄지 않음', () async {
      final honeyzLoad = c.loadGroupLatestVideos();
      await pumpEventQueue();

      global.selectedGroup.value = Group.acaxia;
      final acaxiaLoad = c.loadGroupLatestVideos();
      await pumpEventQueue();

      completeAll(honeyzChannels, 'h');
      await honeyzLoad;
      expect(c.groupLatestVideos, isEmpty);
      expect(c.isGroupVideosLoading.value, isTrue);

      completeAll(acaxiaChannels, 'a');
      await acaxiaLoad;
      expect(c.isGroupVideosLoading.value, isFalse);
    });

    test('새로고침에서 일부 채널만 성공하면 이전 캐시의 영상을 이어 쓴다', () async {
      final firstLoad = c.loadGroupLatestVideos();
      await pumpEventQueue();
      for (var i = 0; i < honeyzChannels.length; i++) {
        service.pending[honeyzChannels[i]]!.complete([
          YouTubeVideoModel(
            videoId: 'old_$i',
            publishedAt: DateTime.utc(2026, 1, 1 + i),
          ),
        ]);
      }
      await firstLoad;
      final before = [for (final v in c.groupLatestVideos) v.videoId];
      expect(before, hasLength(honeyzChannels.length));

      final refresh = c.loadGroupLatestVideos(forceRefresh: true);
      await pumpEventQueue();
      // 첫 채널만 새 영상으로 성공 — 끝나기 전에는 보여주던 목록을 그대로 둔다.
      service.pending[honeyzChannels.first]!.complete([
        YouTubeVideoModel(videoId: 'new_0', publishedAt: DateTime.utc(2026, 2)),
      ]);
      await pumpEventQueue();
      expect([for (final v in c.groupLatestVideos) v.videoId], before);

      for (final id in honeyzChannels.skip(1)) {
        service.pending[id]!.completeError(Exception('404'));
      }
      await refresh;

      final after = [for (final v in c.groupLatestVideos) v.videoId];
      expect(after.first, 'new_0');
      // 실패한 채널의 영상이 사라지지 않는다.
      expect(after, containsAll(['old_3', 'old_2', 'old_1']));
      expect(after, hasLength(5));
    });

    test('새로고침에서 전부 실패하면 보여주던 캐시를 유지한다', () async {
      final firstLoad = c.loadGroupLatestVideos();
      await pumpEventQueue();
      completeAll(honeyzChannels, 'h');
      await firstLoad;
      final before = [for (final v in c.groupLatestVideos) v.videoId];

      final refresh = c.loadGroupLatestVideos(forceRefresh: true);
      await pumpEventQueue();
      for (final id in honeyzChannels) {
        service.pending[id]!.completeError(Exception('500'));
      }
      await refresh;
      expect([for (final v in c.groupLatestVideos) v.videoId], before);
    });
  });

  group('영속 캐시 복원', () {
    test('깨진 항목이 섞여 있어도 나머지 멤버 캐시는 복원된다', () async {
      final first = MemberCatalog.of(Group.honeyz).first;
      SharedPreferences.setMockInitialValues({
        'yt_member_cache_v1': jsonEncode({
          'broken': 'not-a-map',
          'also_broken': {'videos': 'not-a-list'},
          first.key: {
            'lastFetched': DateTime.now().toIso8601String(),
            'videos': [
              {'videoId': 'cached_1', 'title': '캐시 영상'},
            ],
          },
        }),
        'yt_group_cache_v1': '{not json',
      });
      final global = GlobalController()..selectedGroup.value = Group.honeyz;
      final c = YouTubeController(
        globalController: global,
        service: _FakeYouTubeService(),
      )..onInit();

      await c.loadVideos();

      // 신선한 캐시가 있으니 네트워크 응답 없이 바로 보인다.
      expect(c.videoList.single.videoId, 'cached_1');
      expect(c.isLoading.value, isFalse);
    });
  });
}
