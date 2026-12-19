import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mimusic/core/network/server_connectivity.dart';
import 'package:mimusic/core/theme/app_theme.dart';
import 'package:mimusic/features/onboarding/presentation/onboarding_flow.dart';
import 'package:mimusic/presentation/pages/studio_artist_stats_page.dart';
import 'package:mimusic/presentation/pages/studio_track_stats_page.dart';
import 'package:mimusic/presentation/widgets/load_failure.dart';
import 'package:mimusic/presentation/widgets/settings_glass_scaffold.dart';

void main() {
  testWidgets('long titles and onboarding fit a narrow screen', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final screen in [
      const Scaffold(
        body: SettingsGlassAppBar(title: 'Персональные настройки'),
      ),
      OnboardingFlow(onCompleted: () async {}),
    ]) {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.15),
          ),
          child: child!,
        ),
        home: screen,
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });

  for (final page in [
    const StudioArtistStatsPage(),
    const StudioTrackStatsPage(trackId: 1, trackTitle: 'Song'),
  ]) {
    testWidgets('offline ${page.runtimeType} offers retry', (tester) async {
      ServerConnectivity.instance.markOffline();
      addTearDown(ServerConnectivity.instance.resetCache);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.dark, home: page));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(find.byType(LoadFailure), findsOneWidget);
    });
  }
}
