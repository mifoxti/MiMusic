import 'package:flutter/material.dart';

enum RoomPermission {
  pause('Воспроизведение и пауза', 'Play and pause', Icons.pause_circle_outline_rounded),
  seek('Перемотка', 'Seek', Icons.fast_forward_rounded),
  skip('Переключение треков', 'Skip tracks', Icons.skip_next_rounded),
  queue('Изменение очереди', 'Edit queue', Icons.queue_music_rounded),
  shuffle('Перемешивание', 'Shuffle', Icons.shuffle_rounded),
  repeat('Повтор', 'Repeat', Icons.repeat_rounded);

  const RoomPermission(this.ru, this.en, this.icon);
  final String ru;
  final String en;
  final IconData icon;
}

class RoomPermissions extends StatelessWidget {
  const RoomPermissions({
    super.key,
    required this.allowed,
    required this.onChanged,
  });
  final Set<RoomPermission> allowed;
  final ValueChanged<Set<RoomPermission>> onChanged;

  @override
  Widget build(BuildContext context) {
    final en = Localizations.localeOf(context).languageCode == 'en';
    return Column(
      children: [
        for (final permission in RoomPermission.values)
          SwitchListTile.adaptive(
            key: ValueKey(permission),
            contentPadding: EdgeInsets.zero,
            secondary: Icon(permission.icon, size: 21),
            title: Text(
              en ? permission.en : permission.ru,
              style: const TextStyle(fontSize: 15),
            ),
            value: allowed.contains(permission),
            onChanged: (enabled) {
              final next = {...allowed};
              if (enabled) {
                next.add(permission);
              } else {
                next.remove(permission);
              }
              onChanged(next);
            },
          ),
      ],
    );
  }
}
