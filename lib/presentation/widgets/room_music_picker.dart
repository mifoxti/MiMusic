import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/audio/track.dart';
import '../../core/network/search_api.dart';
import '../../core/network/tracks_api.dart';
import '../../core/social/room_queue.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/track_cover.dart';
import '../../features/playlists/domain/entities/playlist.dart';
import '../../features/playlists/domain/repositories/playlists_repository.dart';

Widget queueCover(Track track) => buildTrackCover(
  coverSource: track.coverBytes ?? track.coverAssetPath,
  width: 44,
  height: 44,
  borderRadius: BorderRadius.circular(12),
  placeholder: const Icon(Icons.music_note_rounded),
);

Future<List<Track>?> pickQueueMusic(
  BuildContext context, {
  required PlaylistsRepository repository,
  required List<Track> existing,
  Set<String> favorites = const {},
  Future<List<Track>> Function()? loadTracks,
  Future<List<Track>> Function(String)? searchTracks,
}) => showModalBottomSheet<List<Track>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _MusicPicker(
    repository: repository,
    loadTracks: loadTracks,
    searchTracks: searchTracks,
    existing: existing,
    favorites: favorites,
  ),
);

class _MusicPicker extends StatefulWidget {
  const _MusicPicker({
    required this.repository,
    required this.loadTracks,
    required this.searchTracks,
    required this.existing,
    required this.favorites,
  });
  final PlaylistsRepository repository;
  final Future<List<Track>> Function()? loadTracks;
  final Future<List<Track>> Function(String)? searchTracks;
  final List<Track> existing;
  final Set<String> favorites;
  @override
  State<_MusicPicker> createState() => _MusicPickerState();
}

class _MusicPickerState extends State<_MusicPicker> {
  final _api = TracksApi();
  final _singles = <String, Track>{};
  final _groups = <String, List<Track>>{};
  late final _existing = widget.existing.map(roomTrackKey).toSet();
  List<Track> _tracks = [];
  List<Playlist> _playlists = [];
  int _tab = 0;
  bool _loading = true;
  bool _trackError = false, _playlistError = false;
  String? _pending, _error;
  String _query = '';
  final _catalog = SearchApi();
  List<Track> _matches = [];
  Timer? _debounce;
  bool _searching = false;
  bool _searchFailed = false;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _updateSearch(String text, int tab) {
    final query = text.trim().toLowerCase();
    _debounce?.cancel();
    setState(() {
      _query = query;
      _tab = tab;
      _error = null;
      _matches = [];
      _searchFailed = false;
      _searching = tab != 2 && query.length >= 2;
    });
    if (!_searching) {
      _debounce = null;
      return;
    }
    // Only the most recent request may update the visible results.
    late final Timer request;
    _debounce = request = Timer(const Duration(milliseconds: 300), () async {
      try {
        final found = widget.searchTracks != null
            ? await widget.searchTracks!(query)
            : (await _catalog.searchTracks(
                query: query,
              )).map((item) => item.toTrack()).toList();
        if (!mounted || request != _debounce) return;
        setState(() {
          _matches = found;
          _searching = false;
        });
      } catch (_) {
        if (!mounted || request != _debounce) return;
        setState(() {
          _searchFailed = true;
          _searching = false;
        });
      }
    });
  }

  bool get en => Localizations.localeOf(context).languageCode == 'en';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _trackError = false;
      _playlistError = false;
    });
    await Future.wait([
      () async {
        try {
          _tracks = widget.loadTracks != null
              ? await widget.loadTracks!()
              : (await _api.fetchTracks(
                  limit: 200,
                )).map((item) => item.toTrack()).toList();
        } catch (_) {
          _trackError = true;
        }
      }(),
      () async {
        try {
          _playlists = await widget.repository.getPlaylists();
        } catch (_) {
          _playlistError = true;
        }
      }(),
    ]);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _togglePlaylist(Playlist playlist) async {
    if (_pending != null) return;
    if (_groups.containsKey(playlist.id)) {
      setState(() {
        _groups.remove(playlist.id);
        _error = null;
      });
      return;
    }
    setState(() {
      _pending = playlist.id;
      _error = null;
    });
    try {
      final item = playlist.trackAssetPaths.isNotEmpty
          ? playlist
          : await widget.repository.getPlaylist(playlist.id);
      if (!mounted) return;
      if (item == null) throw StateError('Missing playlist');
      if (item.trackAssetPaths.isEmpty) {
        setState(
          () => _error = en ? 'Empty playlist' : 'В этом плейлисте нет треков',
        );
        return;
      }
      final tracks = await resolvePlaylistTracks(
        paths: item.trackAssetPaths,
        known: [
          ..._tracks,
          ..._matches,
          ..._singles.values,
          ...widget.existing,
          ..._groups.values.expand((items) => items),
        ],
        fetch: (id) async => (await _api.fetchTrackById(id)).toTrack(),
      );
      if (!mounted) return;
      setState(() {
        if (tracks.every((track) => _existing.contains(roomTrackKey(track)))) {
          _error = en ? 'Already in queue' : 'Все треки уже в очереди';
        } else {
          _groups[playlist.id] = tracks;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = en
              ? 'Could not load playlist. Try again.'
              : 'Не удалось загрузить плейлист. Попробуйте ещё раз.',
        );
      }
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPaletteExtension.of(context).palette;
    final selected = mergeQueue(
      _singles.values,
      _groups.values.expand((items) => items),
    )..removeWhere((t) => _existing.contains(roomTrackKey(t)));
    final tooMany = selected.length + _existing.length > roomQueueLimit;
    final selectedKeys = selected.map(roomTrackKey).toSet();
    final local = _tracks.where(
      (t) => '${t.title} ${t.artistDisplay}'.toLowerCase().contains(_query),
    );
    final tracks = (_matches.isEmpty ? local : mergeQueue(local, _matches))
        .where(
          (t) =>
              _tab != 1 ||
              widget.favorites.contains(t.assetPath) ||
              widget.favorites.contains(t.audioFilePath),
        )
        .toList();
    final lists = _playlists
        .where((p) => p.title.toLowerCase().contains(_query))
        .toList();
    final count = _tab == 2 ? lists.length : tracks.length;
    final failed = _tab == 2
        ? _playlistError
        : _trackError && _query.length < 2;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final compact = MediaQuery.sizeOf(context).height - keyboard < 430;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: FractionallySizedBox(
        heightFactor: compact ? 1 : .91,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Material(
              color: palette.cardBackground.withValues(alpha: .88),
              child: SafeArea(
                top: false,
                child: Column(
                  children: [
                    if (!compact)
                      Container(
                        width: 42,
                        height: 4,
                        margin: const EdgeInsets.only(top: 10),
                        decoration: BoxDecoration(
                          color: palette.textMuted,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    if (!compact)
                      ListTile(
                        title: Text(
                          en ? 'Add to queue' : 'Добавить в очередь',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 20,
                          ),
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        onChanged: (v) => _updateSearch(v, _tab),
                        decoration: InputDecoration(
                          isDense: true,
                          suffixIcon: keyboard > 0
                              ? IconButton(
                                  icon: const Icon(Icons.keyboard_hide_rounded),
                                  onPressed: () =>
                                      FocusScope.of(context).unfocus(),
                                )
                              : null,
                          prefixIcon: _searching
                              ? const Padding(
                                  padding: EdgeInsets.all(14),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.search),
                          hintText: en
                              ? 'Track, artist or playlist'
                              : 'Трек, исполнитель или плейлист',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                      ),
                    ),
                    if (!compact || keyboard == 0)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                        child: Row(
                          children: [
                            for (final (i, label)
                                in (en
                                        ? ['Tracks', 'Favorites', 'Playlists']
                                        : ['Треки', 'Любимые', 'Плейлисты'])
                                    .indexed)
                              Expanded(
                                child: Semantics(
                                  selected: _tab == i,
                                  child: TextButton(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      foregroundColor: _tab == i
                                          ? palette.textPrimary
                                          : palette.textSecondary,
                                      backgroundColor: _tab == i
                                          ? palette.accent.withValues(
                                              alpha: .21,
                                            )
                                          : Colors.transparent,
                                    ),
                                    onPressed: () => _updateSearch(_query, i),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(label, maxLines: 1),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : failed
                          ? Center(
                              child: TextButton(
                                onPressed: _load,
                                child: Text(
                                  en ? 'Retry' : 'Повторить загрузку',
                                ),
                              ),
                            )
                          : count == 0 && _searching
                          ? const SizedBox.shrink()
                          : count == 0 && _searchFailed
                          ? Center(
                              child: TextButton(
                                onPressed: () => _updateSearch(_query, _tab),
                                child: Text(
                                  en ? 'Retry search' : 'Повторить поиск',
                                ),
                              ),
                            )
                          : count == 0
                          ? Center(
                              child: Text(
                                en ? 'No results' : 'Ничего не найдено',
                              ),
                            )
                          : ListView.builder(
                              key: ValueKey((_tab, _query)),
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              itemCount: count,
                              itemBuilder: (context, index) {
                                if (_tab == 2) {
                                  final p = lists[index];
                                  final selected = _groups.containsKey(p.id);
                                  return ListTile(
                                    selected: selected,
                                    leading: Icon(
                                      p.isLiked
                                          ? Icons.favorite_rounded
                                          : Icons.library_music_rounded,
                                    ),
                                    title: Text(
                                      p.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text(
                                      en
                                          ? 'Tracks · ${p.displayTrackCount}'
                                          : 'Треков · ${p.displayTrackCount}',
                                    ),
                                    trailing: _pending == p.id
                                        ? const SizedBox.square(
                                            dimension: 22,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : Icon(
                                            selected
                                                ? Icons.check_circle
                                                : Icons.add_circle_outline,
                                          ),
                                    onTap: _pending == null
                                        ? () => _togglePlaylist(p)
                                        : null,
                                  );
                                }
                                final t = tracks[index], key = roomTrackKey(t);
                                final already = _existing.contains(key),
                                    selected = selectedKeys.contains(key);
                                final fromList =
                                    selected && !_singles.containsKey(key);
                                return ListTile(
                                  leading: queueCover(t),
                                  selected: selected,
                                  title: Text(
                                    t.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    already
                                        ? (en ? 'In queue' : 'В очереди')
                                        : fromList
                                        ? (en
                                              ? 'From playlist'
                                              : 'Из плейлиста')
                                        : t.artistDisplay,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: Icon(
                                    already || selected
                                        ? Icons.check_circle
                                        : Icons.add_circle_outline,
                                  ),
                                  onTap: already || fromList
                                      ? null
                                      : () => setState(() {
                                          if (selected) {
                                            _singles.remove(key);
                                          } else {
                                            _singles[key] = t;
                                          }
                                          _error = null;
                                        }),
                                );
                              },
                            ),
                    ),
                    if (tooMany || _error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          tooMany
                              ? (en
                                    ? 'Queue limit is 1000 tracks'
                                    : 'В очереди может быть до 1000 треков')
                              : _error!,
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed:
                              selected.isEmpty || tooMany || _pending != null
                              ? null
                              : () => Navigator.pop(context, selected),
                          icon: const Icon(Icons.playlist_add_rounded),
                          label: Text(
                            en
                                ? 'Add · ${selected.length}'
                                : 'Добавить · ${selected.length}',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
