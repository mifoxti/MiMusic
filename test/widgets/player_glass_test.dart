import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mimusic/core/audio/track.dart';
import 'package:mimusic/features/player/presentation/widgets/expandable_player_dock.dart';
import 'package:mimusic/core/player/player_cover_glass_colors.dart';
import 'package:mimusic/core/player/player_glass_shell.dart';
import 'package:mimusic/core/theme/app_theme.dart';
import 'package:mimusic/features/home/presentation/widgets/floating_mini_player.dart';

import 'package:mimusic/features/player/presentation/widgets/player_morph.dart';

void main() {
  testWidgets('compact art has the same bounds on both sides of the handoff', (
    tester,
  ) async {
    final animation = AnimationController(vsync: tester, value: 0.999);
    addTearDown(animation.dispose);
    final cover = GlobalKey();
    for (final side in [180.0, 260.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerMorph(
            expansion: animation,
            coverSize: side,
            cover: ColoredBox(key: cover, color: Colors.red),
            play: const SizedBox.shrink(),
            panel: (art, play) => Column(children: [art, play]),
          ),
        ),
      );
      final art = find.byKey(cover);
      expect(tester.getSize(art), Size.square(side));
      final center = tester.getCenter(art);
      animation.value = 1;
      await tester.pump();
      expect(tester.getSize(art), Size.square(side));
      expect((tester.getCenter(art) - center).distance, lessThan(0.1));
      animation.value = 0.999;
      await tester.pump();
    }
  });

  testWidgets('cover and pause move continuously and rejoin the scroller', (
    tester,
  ) async {
    final animation = AnimationController(vsync: tester);
    addTearDown(animation.dispose);
    final cover = GlobalKey();
    final play = GlobalKey();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 550,
            child: PlayerMorph(
              expansion: animation,
              cover: ColoredBox(key: cover, color: Colors.red),
              play: GestureDetector(
                key: play,
                onTap: () => taps++,
                child: const ColoredBox(color: Colors.blue),
              ),
              panel: (art, button) => SingleChildScrollView(
                child: Column(
                  children: [
                    const SizedBox(height: 50),
                    art,
                    const SizedBox(height: 100),
                    button,
                    const SizedBox(height: 300),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final art = find.byKey(cover);
    final button = find.byKey(play);
    final original = tester.element(art);
    expect(tester.getCenter(art), const Offset(348, 32));
    expect(tester.getCenter(button), const Offset(42, 32));
    for (final value in [0.35, 0.65, 0.999, 1.0, 0.7, 0.3, 1.0]) {
      animation.value = value;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.element(art), same(original));
      final u = Curves.easeInOutCubic.transform(value);
      final imageCenter = tester.getCenter(art);
      final playCenter = tester.getCenter(button);
      expect(imageCenter.dy, closeTo(32 + (180 - 32) * u, 0.1));
      expect(playCenter.dy, closeTo(32 + (448 - 32) * u, 0.1));
      expect(imageCenter.dx, inInclusiveRange(199.99, 348.01));
      expect(playCenter.dx, inInclusiveRange(41.99, 200.01));
      if (u > 0.6) {
        expect((imageCenter.dx - playCenter.dx).abs(), lessThan(21));
      }
    }
    expect(tester.getCenter(art), const Offset(200, 180));
    expect(tester.getCenter(button), const Offset(200, 448));
    await tester.tap(button);
    expect(taps, 1);
    await tester.drag(art, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(tester.getCenter(button).dy, lessThan(448));
    animation.value = 0.85;
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  test('the mini player stays above the bottom gesture inset', () {
    const size = Size(400, 800);
    final rect = collapsedMiniRectInOverlay(size, bottomInset: 24);
    expect(rect, collapsedMiniRectInOverlay(size).translate(0, -24));
  });

  testWidgets('a position tick only highlights the newly played region', (
    tester,
  ) async {
    final position = ValueNotifier(const Duration(seconds: 2));
    addTearDown(position.dispose);
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: 360,
              child: MiniPlayerInterior(
                track: const Track(assetPath: 'test', title: 'Track'),
                duration: const Duration(seconds: 10),
                positionListenable: position,
              ),
            ),
          ),
        ),
      ),
    );

    Future<List<int>?> samples() => tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      try {
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        return [
          for (final x in [50, 130, 230])
            bytes.getUint32((4 * image.width + x) * 4),
        ];
      } finally {
        image.dispose();
      }
    });

    final before = (await samples())!;
    position.value = const Duration(seconds: 5);
    await tester.pump();
    final after = (await samples())!;
    expect(after[0], before[0]);
    expect(after[1], isNot(before[1]));
    expect(after[2], before[2]);
    expect(after[2], 0, reason: 'Unplayed glass has no progress overlay');
  });

  testWidgets(
    'glass keeps both endpoints mounted when reversing and resizing',
    (tester) async {
      for (final t in [0.0, 0.35, 0.99, 1.0, 0.98, 0.5, 0.0]) {
        final size = t > 0.9 ? const Size(400, 560) : const Size(360, 520);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              child: SizedBox(
                width: size.width - 24 * (1 - t),
                height: 64 + (size.height - 64) * t,
                child: PlayerGlassShell(
                  colors: PlayerCoverGlassColors.fallback,
                  isDark: true,
                  expansion: t,
                  fullSize: size,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );
        expect(find.byType(SnapshotWidget), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      }
    },
  );
}
