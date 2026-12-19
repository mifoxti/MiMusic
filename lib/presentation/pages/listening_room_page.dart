import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/audio/audio_player_service.dart';
import '../../core/audio/track.dart';
import '../../core/auth/auth_session_store.dart';
import '../../core/constants/app_constants.dart';
import '../../core/l10n/app_localization.dart';
import '../../core/network/colisten_api.dart';
import '../../core/network/friends_api.dart';
import '../../core/network/tracks_api.dart';
import '../../core/player/full_player_visibility.dart';
import '../../core/player/player_dock_host.dart';
import '../../core/social/colisten_controller.dart';
import '../../core/social/listening_room_session.dart';
import '../../core/theme/app_theme.dart';
import '../../features/playlists/data/repositories/session_aware_playlists_repository.dart';
import '../../core/social/room_queue.dart';
import '../widgets/room_music_picker.dart';
import '../widgets/room_permissions.dart';
import '../../features/playlists/domain/repositories/playlists_repository.dart';

enum _RoomType { private, open }

class ListeningRoomPage extends StatefulWidget {
  const ListeningRoomPage({super.key, this.audioPlayerService});

  static const String routeName = 'mimusic_listening_room';
  final AudioPlayerService? audioPlayerService;

  @override
  State<ListeningRoomPage> createState() => _ListeningRoomPageState();
}

class _ListeningRoomPageState extends State<ListeningRoomPage> {
  _RoomType _roomType = _RoomType.private;
  Set<RoomPermission> _allowed = {};
  final Set<int> _selectedFriendIds = {};
  final _selection = <Track>[];
  final PlaylistsRepository _playlistRepo = SessionAwarePlaylistsRepository();
  List<FriendRemoteDto> _serverFriends = const [];
  bool _creatingRoom = false;

  @override
  void initState() {
    super.initState();
    if (FullPlayerVisibility.open.value) {
      PlayerDockHost.collapse();
    }
    widget.audioPlayerService?.addListener(_onAudioServiceChanged);
    unawaited(_loadServerFriends());
  }

  Future<void> _loadServerFriends() async {
    try {
      final acc = await AuthSessionStore.readAccount();
      if (!mounted) return;
      if (acc == null || acc.sessionToken.trim().isEmpty) return;
      final rows = await FriendsApi().fetchFriends();
      if (!mounted) return;
      setState(() => _serverFriends = rows);
    } catch (_) {}
  }

  @override
  void dispose() {
    widget.audioPlayerService?.removeListener(_onAudioServiceChanged);
    super.dispose();
  }

  void _onAudioServiceChanged() {
    if (mounted) setState(() {});
  }

  List<Track> _queueTracksFromSelection() {
    final current = widget.audioPlayerService?.currentTrack;
    return mergeQueue([?current], _selection);
  }

  Future<void> _chooseMusic() async {
    final result = await pickQueueMusic(
      context,
      repository: _playlistRepo,
      existing: _queueTracksFromSelection(),
      favorites: widget.audioPlayerService?.likedPaths ?? const {},
    );
    if (!mounted || result == null) return;
    setState(() => _selection.addAll(result));
  }

  Track _primaryTrackForRoom(AudioPlayerService? service, List<Track> queue) {
    final current = service?.currentTrack;
    if (current != null && queue.any((t) => t.assetPath == current.assetPath)) {
      return current;
    }
    return queue.first;
  }

  Future<void> _syncLocalPlayerQueue(
    AudioPlayerService service,
    List<Track> queue,
  ) async {
    if (queue.isEmpty) return;
    final current = service.currentTrack;
    final currentInQueue =
        current != null && queue.any((t) => t.assetPath == current.assetPath);
    if (!currentInQueue) {
      await service.playTrack(
        queue.first,
        queue: queue,
        leaveListeningRoomSession: false,
        autoPlay: service.isPlaying,
      );
      return;
    }
    await service.replaceQueueFromRoomSync(queue);
  }

  Future<void> _bootstrapCreatedRoom({
    required String roomId,
    required List<Track> queue,
    required AudioPlayerService? service,
    required List<int> inviteUserIds,
  }) async {
    if (!ListeningRoomSession.instance.active) return;
    if (service == null) {
      debugPrint('[colisten] bootstrap skipped: no AudioPlayerService');
      return;
    }
    try {
      // Publish the selected queue from the first host snapshot.
      await _syncLocalPlayerQueue(service, queue);
      if (!ListeningRoomSession.instance.active) return;
      await ColistenController.instance
          .connectHost(roomId: roomId, audio: service)
          .timeout(const Duration(seconds: 12));
      debugPrint('[colisten] bootstrap connectHost ok room=$roomId');
    } catch (e) {
      debugPrint('[colisten] bootstrap connectHost failed room=$roomId: $e');
      ListeningRoomSession.instance.end();
      return;
    }
    if (inviteUserIds.isEmpty) return;
    try {
      await ColistenApi()
          .inviteUsers(roomId: roomId, userIds: inviteUserIds)
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('[colisten] bootstrap invite failed room=$roomId: $e');
    }
  }

  Future<void> _createRoom() async {
    if (_creatingRoom || widget.audioPlayerService == null) return;
    _creatingRoom = true;
    if (mounted) setState(() {});

    try {
      final queue = _queueTracksFromSelection();
      if (queue.isEmpty) return;

      final service = widget.audioPlayerService;
      final acc = await AuthSessionStore.readAccount();
      if (acc == null || acc.sessionToken.trim().isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.t('friends.loginToFriend'))),
        );
        return;
      }

      final nick = acc.nickname.trim().isEmpty ? 'user' : acc.nickname;
      final primary = _primaryTrackForRoom(service, queue);
      final queueTrackKeys = queue
          .map(
            (t) => TracksApi().trackKeyForPaths(
              assetPath: t.assetPath,
              audioFilePath: t.audioFilePath,
            ),
          )
          .toList();
      final tid = TracksApi().resolveServerTrackId(
        assetPath: primary.assetPath,
        audioFilePath: primary.audioFilePath,
      );
      final trackKey = TracksApi().trackKeyForPaths(
        assetPath: primary.assetPath,
        audioFilePath: primary.audioFilePath,
      );
      final pos = service == null
          ? 0.0
          : service.enginePosition.inMilliseconds / 1000.0;
      final playing = service?.isPlaying ?? false;
      final shuffleEnabled = service?.shuffleEnabled ?? false;
      final repeatMode = service?.roomRepeatModeWire ?? 'off';

      final roomId = await ColistenApi()
          .createRoom(
            isOpen: _roomType == _RoomType.open,
            trackId: tid,
            trackKey: trackKey,
            queueTrackKeys: queueTrackKeys,
            positionSeconds: pos,
            playing: playing,
            shuffleEnabled: shuffleEnabled,
            repeatMode: repeatMode,
            controlPauseHostOnly: !_allowed.contains(RoomPermission.pause),
            controlSeekHostOnly: !_allowed.contains(RoomPermission.seek),
            controlShuffleHostOnly: !_allowed.contains(RoomPermission.shuffle),
            controlRepeatHostOnly: !_allowed.contains(RoomPermission.repeat),
            controlSkipHostOnly: !_allowed.contains(RoomPermission.skip),
            controlPlaylistHostOnly: !_allowed.contains(RoomPermission.queue),
          )
          .timeout(const Duration(seconds: 15));

      ListeningRoomSession.instance.start(
        roomTitle: _roomType == _RoomType.private
            ? 'Private room'
            : 'Open room',
        listeners: <String>[nick],
        hostUsername: nick,
        currentUsername: nick,
        privateRoom: _roomType == _RoomType.private,
        pauseHostOnly: !_allowed.contains(RoomPermission.pause),
        seekHostOnly: !_allowed.contains(RoomPermission.seek),
        shuffleHostOnly: !_allowed.contains(RoomPermission.shuffle),
        repeatHostOnly: !_allowed.contains(RoomPermission.repeat),
        skipHostOnly: !_allowed.contains(RoomPermission.skip),
        playlistHostOnly: !_allowed.contains(RoomPermission.queue),
        selectedPlaylists: const [],
        queue: queue,
      );

      final inviteIds = _selectedFriendIds.toList();
      if (!mounted) return;
      _creatingRoom = false;
      setState(() {});
      Navigator.of(context).pop();
      PlayerDockHost.expand();

      unawaited(
        _bootstrapCreatedRoom(
          roomId: roomId,
          queue: queue,
          service: service,
          inviteUserIds: inviteIds,
        ),
      );
    } on TimeoutException {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.t('common.errorLoading'))));
    } catch (e) {
      debugPrint('[colisten] create room failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.t('common.errorLoading'))));
    } finally {
      _creatingRoom = false;
      if (mounted) setState(() {});
    }
  }

  void _leaveWizard() {
    if (FullPlayerVisibility.open.value) {
      PlayerDockHost.collapse();
    }
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPaletteExtension.of(context).palette;
    final en = Localizations.localeOf(context).languageCode == 'en';
    final queue = _queueTracksFromSelection();
    final current = widget.audioPlayerService?.currentTrack;
    return PopScope(
      canPop: !_creatingRoom,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _creatingRoom) return;
        _leaveWizard();
      },
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              palette.gradientStart,
              palette.gradientMiddle,
              palette.gradientEnd,
            ],
          ),
        ),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            foregroundColor: palette.textPrimary,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: _creatingRoom ? null : _leaveWizard,
            ),
            title: Text(en ? 'New room' : 'Новая комната'),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                onPressed: queue.isEmpty || _creatingRoom ? null : _createRoom,
                icon: _creatingRoom
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.headphones_rounded),
                label: Text(
                  en
                      ? 'Create room · ${queue.length}'
                      : 'Создать комнату · ${queue.length}',
                ),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
              ),
            ),
          ),
          body: AbsorbPointer(
            absorbing: _creatingRoom,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              children: [
                _glassCard(
                  context,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        en ? 'Who can join' : 'Кто может войти',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      SegmentedButton<_RoomType>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: _RoomType.private,
                            icon: const Icon(Icons.lock_outline_rounded),
                            label: Text(en ? 'Friends' : 'Друзья'),
                          ),
                          ButtonSegment(
                            value: _RoomType.open,
                            icon: const Icon(Icons.public_rounded),
                            label: Text(en ? 'Everyone' : 'Все'),
                          ),
                        ],
                        selected: {_roomType},
                        onSelectionChanged: (v) =>
                            setState(() => _roomType = v.first),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _roomType == _RoomType.private
                            ? (en
                                  ? 'Only friends can join.'
                                  : 'Войти смогут только друзья.')
                            : (en
                                  ? 'Anyone can find this room.'
                                  : 'Комната появится в списке открытых.'),
                        style: TextStyle(color: palette.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _glassCard(
                  context,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        en
                            ? 'Queue · ${queue.length}'
                            : 'Очередь · ${queue.length}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (queue.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Text(
                            en
                                ? 'Choose songs or a playlist to start.'
                                : 'Выберите треки или плейлист для начала.',
                            style: TextStyle(color: palette.textSecondary),
                          ),
                        ),
                      if (queue.isNotEmpty)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 265),
                          child: ListView.builder(
                            shrinkWrap: true,
                            primary: false,
                            itemCount: queue.length,
                            itemBuilder: (_, index) {
                              final track = queue[index];
                              final pinned = current != null && index == 0;
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: queueCover(track),
                                title: Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  pinned
                                      ? (en ? 'Current track' : 'Текущий трек')
                                      : track.artistDisplay,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: pinned
                                    ? Icon(
                                        Icons.graphic_eq_rounded,
                                        color: palette.accent,
                                      )
                                    : IconButton(
                                        tooltip: en ? 'Remove' : 'Убрать',
                                        icon: const Icon(
                                          Icons.remove_circle_outline,
                                        ),
                                        onPressed: () => setState(
                                          () => _selection.remove(track),
                                        ),
                                      ),
                              );
                            },
                          ),
                        ),
                      OutlinedButton.icon(
                        onPressed: _chooseMusic,
                        icon: const Icon(Icons.add_rounded),
                        label: Text(en ? 'Add music' : 'Добавить музыку'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _glassCard(
                  context,
                  child: Column(
                    children: [
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        leading: const Icon(Icons.tune_rounded),
                        title: Text(en ? 'Guest permissions' : 'Права гостей'),
                        subtitle: Text(
                          _allowed.isEmpty
                              ? (en ? 'Listen only' : 'Только прослушивание')
                              : (en
                                    ? 'Allowed · ${_allowed.length} of 6'
                                    : 'Разрешено · ${_allowed.length} из 6'),
                        ),
                        children: [
                          RoomPermissions(
                            allowed: _allowed,
                            onChanged: (value) =>
                                setState(() => _allowed = value),
                          ),
                        ],
                      ),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        leading: const Icon(Icons.person_add_alt_rounded),
                        title: Text(
                          en ? 'Invite friends' : 'Пригласить друзей',
                        ),
                        subtitle: Text(
                          en
                              ? 'Selected · ${_selectedFriendIds.length}'
                              : 'Выбрано · ${_selectedFriendIds.length}',
                        ),
                        children: [
                          if (_serverFriends.isEmpty)
                            Text(
                              en
                                  ? 'No friends available'
                                  : 'Нет доступных друзей',
                            ),
                          for (final friend in _serverFriends)
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text('@${friend.username}'),
                              value: _selectedFriendIds.contains(friend.id),
                              onChanged: (v) => setState(() {
                                if (v == true) {
                                  _selectedFriendIds.add(friend.id);
                                } else {
                                  _selectedFriendIds.remove(friend.id);
                                }
                              }),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _glassCard(BuildContext context, {required Widget child}) {
    final palette = AppPaletteExtension.of(context).palette;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppConstants.radiusLarge),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: palette.cardBackground.withValues(alpha: 0.46),
            borderRadius: BorderRadius.circular(AppConstants.radiusLarge),
            border: Border.all(
              color: palette.textPrimary.withValues(alpha: 0.14),
            ),
          ),
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ),
    );
  }
}
