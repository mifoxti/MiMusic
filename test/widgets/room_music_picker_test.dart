import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mimusic/core/audio/track.dart';
import 'package:mimusic/core/theme/app_theme.dart';
import 'package:mimusic/features/playlists/domain/entities/playlist.dart';
import 'package:mimusic/features/playlists/domain/repositories/playlists_repository.dart';
import 'package:mimusic/presentation/widgets/room_music_picker.dart';

class _Playlists implements PlaylistsRepository {
  @override
  Future<List<Playlist>> getPlaylists() async => [
    const Playlist(id: 'srv:1', title: 'Night set', remoteTrackCount: 3),
  ];

  @override
  Future<Playlist?> getPlaylist(String id) async => Playlist(
    id: id,
    title: 'Night set',
    trackAssetPaths: const [
      'server_track_3',
      'server_track_2',
      'server_track_1',
    ],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'phone picker filters, resolves playlist details and submits only new tracks',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final tracks = [
        for (final n in [1, 2, 3])
          Track(assetPath: 'server_track_$n', title: 'Song $n'),
      ];
      List<Track>? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await pickQueueMusic(
                    context,
                    repository: _Playlists(),
                    existing: [tracks.first],
                    favorites: {tracks[1].assetPath},
                    loadTracks: () async => tracks,
                  );
                },
                child: const Text('Choose'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Choose'));
      await tester.pumpAndSettle();
      expect(find.text('In queue'), findsOneWidget);
      await tester.tap(find.text('Favorites'));
      await tester.pumpAndSettle();
      expect(find.text('Song 1'), findsNothing);
      await tester.tap(find.text('Song 2'));
      await tester.pumpAndSettle();
      expect(find.text('Add · 1'), findsOneWidget);
      await tester.tap(find.text('Playlists'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'night');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Night set'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add · 2'));
      await tester.pumpAndSettle();
      expect(result?.map((t) => t.title), ['Song 2', 'Song 3']);
    },
  );
}
