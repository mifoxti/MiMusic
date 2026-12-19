import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mimusic/core/audio/track.dart';
import 'package:mimusic/core/social/room_queue.dart';
import 'package:mimusic/presentation/widgets/room_permissions.dart';

Track track(int id) => Track(assetPath: 'server_track_$id', title: 'Track $id');

void main() {
  test(
    'playlist order, repeats and cached aliases produce a single queue',
    () async {
      const cached = Track(
        assetPath: 'cached',
        audioFilePath: 'https://example.test/tracks/1/stream',
        title: 'one',
      );
      final fetched = <int>[];
      final result = await resolvePlaylistTracks(
        paths: [3, 2, 1, 2].map((id) => track(id).assetPath),
        known: [track(2)],
        fetch: (id) async {
          fetched.add(id);
          return track(id);
        },
      );
      expect(fetched, [3, 1]);
      expect(result.map(roomTrackKey), ['srv:3', 'srv:2', 'srv:1']);
      final queue = mergeQueue([cached, track(3)], result);
      expect(queue.map(roomTrackKey), ['srv:1', 'srv:3', 'srv:2']);
      expect(queue.first, same(cached));
      expect(mergeQueue(queue, result), queue);
    },
  );
  test('a failed track cannot silently add half a playlist', () async {
    await expectLater(
      resolvePlaylistTracks(
        paths: ['server_track_1', 'server_track_2'],
        known: [track(1)],
        fetch: (_) async => throw StateError('unavailable'),
      ),
      throwsStateError,
    );
  });
  testWidgets('guest permissions are independent and reversible', (
    tester,
  ) async {
    var allowed = <RoomPermission>{};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => RoomPermissions(
              allowed: allowed,
              onChanged: (value) => setState(() => allowed = value),
            ),
          ),
        ),
      ),
    );
    for (final item in RoomPermission.values) {
      await tester.tap(find.byKey(ValueKey(item)));
      await tester.pumpAndSettle();
      expect(allowed, {item});
      await tester.tap(find.byKey(ValueKey(item)));
      await tester.pumpAndSettle();
      expect(allowed, isEmpty);
    }
  });
}
