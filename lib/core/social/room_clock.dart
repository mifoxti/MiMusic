/// Maps the server's timeline to the local clock, including time spent loading.
class RoomClock {
  RoomClock({int Function()? now}) : _now = now ?? _systemTime;

  static int _systemTime() => DateTime.now().millisecondsSinceEpoch;
  final int Function() _now;
  int? _offset;
  int? _bestRtt;

  void observe(Map<String, dynamic> message) {
    final server = (message['serverTimeMs'] as num?)?.toInt();
    if (server == null || server <= 0) return;
    final now = _now();
    if (message['type'] != 'pong') {
      _offset ??= server - now;
      return;
    }
    final sent = (message['clientTimeMs'] as num?)?.toInt();
    if (sent == null) return;
    final rtt = now - sent;
    if (rtt < 0 || rtt > 2000) return;
    if (_bestRtt != null && rtt > _bestRtt! + 50) return;
    if (_bestRtt == null || rtt < _bestRtt!) _bestRtt = rtt;
    _offset = server - now + (rtt ~/ 2);
  }

  double position(Map<String, dynamic> state) {
    final value = (state['positionSeconds'] ?? state['position']) as num?;
    final position = value?.toDouble() ?? 0;
    final anchor = (state['wallClockMs'] as num?)?.toInt() ?? 0;
    if (state['playing'] != true || anchor <= 0) return position;
    final elapsed = _now() + (_offset ?? 0) - anchor;
    return elapsed > 0 ? position + elapsed / 1000 : position;
  }

  static int toleranceMs(bool playing) => playing ? 110 : 15;
}
