import 'package:flutter_test/flutter_test.dart';
import 'package:mimusic/core/audio/track.dart';

void main() {
  const song = Track(assetPath: 'server_track_1', title: 'One');
  const other = Track(assetPath: 'server_track_2', title: 'Two');
  const cached = Track(
    assetPath: 'server_track_1',
    title: 'One',
    audioFilePath: '/cache/1.mp3',
  );

  test('a different collection should start its own queue', () {
    expect(sameTrackOrder([song], [other]), isFalse);
    expect(sameTrackOrder([song, other], [song]), isFalse);
    expect(sameTrackOrder([song, other], [other, song]), isFalse);
    expect(sameTrackOrder([song, song], [song, other]), isFalse);
    expect(sameTrackOrder([], []), isFalse);
  });

  test('an offline copy still belongs to the active queue', () {
    expect(sameTrackOrder([cached, other], [song, other]), isTrue);
  });
}
