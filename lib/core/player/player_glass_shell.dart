import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../theme/app_glass.dart';
import 'player_corner_gradient.dart';
import 'player_cover_glass_colors.dart';

/// Декод обложки для фона: сильный blur, полный размер не нужен.
const int _kShellCoverDecodeSide = 192;

/// Фон плеера: blur контента приложения + размытая обложка + 4 угловых цвета + лёгкая вуаль.
class PlayerGlassShell extends StatelessWidget {
  const PlayerGlassShell({
    super.key,
    required this.colors,
    required this.isDark,
    required this.child,
    this.coverBytes,
    this.underColors,
    this.underCoverBytes,
    this.crossfade = 1.0,
    this.borderRadius,
    this.borderWidth = 1,
    this.showBorder = true,
    this.blurSigma,
    this.boxShadow,

    /// Полный плеер: размытый контент приложения под стеклом, обложка только лёгким оттенком.
    this.seeThrough = false,
    this.expansion,
    this.fullSize,
    this.blurOnly = false,
  });

  final PlayerCoverGlassColors colors;
  final bool isDark;
  final Widget child;
  final Uint8List? coverBytes;
  final PlayerCoverGlassColors? underColors;
  final Uint8List? underCoverBytes;
  final double crossfade;
  final bool seeThrough;
  final double? expansion;
  final Size? fullSize;
  final BorderRadius? borderRadius;
  final double borderWidth;
  final bool showBorder;
  final double? blurSigma;
  final List<BoxShadow>? boxShadow;
  final bool blurOnly;

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? BorderRadius.zero;
    final sigma = blurOnly
        ? (blurSigma ?? AppGlass.blurSigma)
        : (blurSigma ?? 0);
    final t = crossfade.clamp(0.0, 1.0);
    final blend = underColors != null;
    final backOpacity = blend ? (1.0 - t).clamp(0.0, 1.0) : 0.0;
    final frontOpacity = blend ? t : 1.0;

    if (blurOnly) {
      return ClipRRect(
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: showBorder
                ? Border.all(color: colors.border(isDark), width: borderWidth)
                : null,
          ),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              if (sigma > 0.5)
                Positioned.fill(
                  child: ClipRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(
                        sigmaX: sigma,
                        sigmaY: sigma,
                        tileMode: TileMode.decal,
                      ),
                      child: const ColoredBox(color: Color(0x00000000)),
                    ),
                  ),
                ),
              child,
            ],
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: showBorder
              ? Border.all(color: colors.border(isDark), width: borderWidth)
              : null,
          boxShadow: boxShadow,
        ),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            if (sigma > 0.5)
              Positioned.fill(
                child: ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(
                      sigmaX: sigma,
                      sigmaY: sigma,
                      tileMode: TileMode.decal,
                    ),
                    child: const ColoredBox(color: Color(0x00000000)),
                  ),
                ),
              ),
            Positioned.fill(
              child: RepaintBoundary(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (blend && backOpacity > 0)
                      Positioned.fill(
                        child: Opacity(
                          opacity: backOpacity,
                          child: _GlassTransition(
                            fullSize: fullSize,
                            progress: expansion ?? (seeThrough ? 1.0 : 0.0),
                            colors: underColors!,
                            coverBytes: underCoverBytes,
                            isDark: isDark,
                          ),
                        ),
                      ),
                    if (frontOpacity > 0)
                      Positioned.fill(
                        child: Opacity(
                          opacity: frontOpacity,
                          child: _GlassTransition(
                            fullSize: fullSize,
                            progress: expansion ?? (seeThrough ? 1.0 : 0.0),
                            colors: colors,
                            coverBytes: coverBytes,
                            isDark: isDark,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

/// Rasterize the two fixed endpoints once instead of filtering four gradients
/// and cover art at every intermediate panel size.
class _GlassTransition extends StatefulWidget {
  const _GlassTransition({
    required this.colors,
    required this.coverBytes,
    required this.isDark,
    required this.fullSize,
    required this.progress,
  });
  final PlayerCoverGlassColors colors;
  final Uint8List? coverBytes;
  final bool isDark;
  final Size? fullSize;
  final double progress;
  @override
  State<_GlassTransition> createState() => _GlassTransitionState();
}

class _GlassTransitionState extends State<_GlassTransition> {
  // Only blurred artwork is downsampled. Keep the blur radius in screen coordinates.
  static const _scale = 0.25;
  final _cache = SnapshotController(allowSnapshotting: true);
  bool _decoded = false;

  void _onDecoded() {
    if (_decoded) return;
    _decoded = true;
    _cache.clear();
  }

  @override
  void didUpdateWidget(_GlassTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.coverBytes != oldWidget.coverBytes) _decoded = false;
    if (widget.colors != oldWidget.colors ||
        widget.coverBytes != oldWidget.coverBytes ||
        widget.isDark != oldWidget.isDark) {
      _cache.clear();
    }
  }

  @override
  void dispose() {
    _cache.dispose();
    super.dispose();
  }

  Widget layer(bool expanded) => _GlassBackdropLayer(
    colors: widget.colors,
    coverBytes: widget.coverBytes,
    isDark: widget.isDark,
    seeThrough: expanded,
    scale: widget.fullSize == null ? 1 : _scale,
    onDecoded: widget.fullSize == null ? null : _onDecoded,
  );
  @override
  Widget build(BuildContext context) {
    final t = widget.progress;
    final size = widget.fullSize;
    if (size == null) return layer(t == 1);
    Widget surface(bool expanded, double opacity) => Opacity(
      opacity: opacity,
      child: FittedBox(
        fit: BoxFit.fill,
        child: SizedBox(
          width: (expanded ? size.width : size.width - 24) * _scale,
          height: (expanded ? size.height : 64) * _scale,
          child: SnapshotWidget(
            controller: _cache,
            autoresize: true,
            child: layer(expanded),
          ),
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [surface(false, 1 - t), surface(true, t)],
    );
  }
}

class _GlassBackdropLayer extends StatelessWidget {
  const _GlassBackdropLayer({
    required this.colors,
    required this.coverBytes,
    required this.isDark,
    required this.seeThrough,
    required this.scale,
    required this.onDecoded,
  });

  final PlayerCoverGlassColors colors;
  final Uint8List? coverBytes;
  final bool isDark;
  final bool seeThrough;

  final double scale;
  final VoidCallback? onDecoded;

  @override
  Widget build(BuildContext context) {
    final cornerTint = colors.glassLayerTint(
      isDark: isDark,
      seeThrough: seeThrough,
    );
    final scrimAlpha = seeThrough
        ? (isDark ? 0.10 : 0.06)
        : (isDark ? 0.22 : 0.14);
    final frostAlpha = seeThrough
        ? (isDark ? 0.03 : 0.04)
        : (isDark ? 0.05 : 0.07);
    final coverOpacity = seeThrough ? 0.38 : 1.0;
    final sigma = (seeThrough ? 40.0 : 52.0) * scale;
    final coverBlur = ImageFilter.blur(
      sigmaX: sigma,
      sigmaY: sigma,
      tileMode: TileMode.decal,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        if (coverBytes != null && coverBytes!.isNotEmpty)
          Positioned.fill(
            child: Opacity(
              opacity: coverOpacity,
              child: ImageFiltered(
                imageFilter: coverBlur,
                child: Image.memory(
                  coverBytes!,
                  frameBuilder: onDecoded == null
                      ? null
                      : (context, child, frame, sync) {
                          if (!sync && frame == 0) onDecoded!();
                          return child;
                        },
                  fit: BoxFit.cover,
                  cacheWidth: _kShellCoverDecodeSide,
                  cacheHeight: _kShellCoverDecodeSide,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.low,
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: ColoredBox(color: Colors.black.withValues(alpha: scrimAlpha)),
        ),
        Positioned.fill(
          child: PlayerCornerHazeLayer(
            colors: cornerTint,
            blurSigma: 18 * scale,
            radius: 1.45,
          ),
        ),
        Positioned.fill(
          child: ColoredBox(color: Colors.white.withValues(alpha: frostAlpha)),
        ),
      ],
    );
  }
}
