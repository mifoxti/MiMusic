import '../audio/track.dart';
import '../network/tracks_api.dart';

const roomQueueLimit = 1000;

final _tracksApi = TracksApi();

String roomTrackKey(Track track) => _tracksApi.trackKeyForPaths(
  assetPath: track.assetPath,
  audioFilePath: track.audioFilePath,
);

/// Keep playback order and the first copy of each track (including cached files).
List<Track> mergeQueue(Iterable<Track> first, Iterable<Track> additions) {
  final tracks = <String, Track>{};
  for (final track in first.followedBy(additions)) {
    tracks.putIfAbsent(roomTrackKey(track), () => track);
  }
  return tracks.values.toList();
}

/// Fetch missing metadata in small batches without changing playlist order.
Future<List<Track>> resolvePlaylistTracks({
  required Iterable<String> paths,
  required Iterable<Track> known,
  required Future<Track> Function(int) fetch,
}) async {
  final cache = {for (final track in known) track.assetPath: track};
  final keys = paths.toSet().toList();
  final result = <Track>[];
  for (var i = 0; i < keys.length; i += 4) {
    final batch = await Future.wait(
      keys.skip(i).take(4).map((path) async {
        final local = cache[path];
        if (local != null) return local;
        final id = _tracksApi.parseServerTrackId(path);
        if (id == null) throw StateError('Track unavailable');
        return fetch(id);
      }),
    );
    result.addAll(batch);
  }
  return result;
}
