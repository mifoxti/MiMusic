import 'package:flutter_test/flutter_test.dart';
import 'package:mimusic/core/social/room_clock.dart';

void main() {
  test('advances during decoder startup despite phone clock skew', () {
    var now = 900000;
    final clock = RoomClock(now: () => now);
    final state = {
      'playing': true,
      'serverTimeMs': 100000,
      'wallClockMs': 98000,
      'positionSeconds': 4.5,
    };
    clock.observe(state);
    expect(clock.position(state), 6.5);
    now += 1750;
    expect(clock.position(state), 8.25);
    expect(clock.position({...state, 'playing': false}), 4.5);
    expect(clock.position({'playing': true, 'position': 10}), 10);
  });

  test('calibrates at the ping midpoint and ignores late replies', () {
    final clock = RoomClock(now: () => 10000);
    final state = {'playing': true, 'wallClockMs': 20000, 'position': 1};
    clock.observe({'type': 'pong', 'clientTimeMs': 9920, 'serverTimeMs': 20000});
    expect(clock.position(state), 1.04);
    clock.observe({'type': 'pong', 'clientTimeMs': 9100, 'serverTimeMs': 21000});
    expect(clock.position(state), 1.04);
    expect(clock.position({...state, 'wallClockMs': 21000}), 1);
  });
}
