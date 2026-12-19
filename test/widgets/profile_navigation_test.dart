import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mimusic/core/theme/app_theme.dart';
import 'package:mimusic/presentation/widgets/collapsing_profile_shell.dart';

Widget _profile(String name) => Scaffold(
  body: CollapsingProfileShell(
    title: name,
    cover: const SizedBox.expand(),
    avatar: const SizedBox.shrink(),
    body: const SizedBox(height: 800),
  ),
);

void main() {
  testWidgets('only a pushed profile shows a back button during navigation', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    final update = ValueNotifier(0);
    addTearDown(update.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        navigatorKey: nav,
        home: ValueListenableBuilder<int>(
          valueListenable: update,
          builder: (_, n, child) => _profile('Me $n'),
        ),
      ),
    );
    final arrow = find.byIcon(Icons.arrow_back_ios_new_rounded);
    expect(arrow, findsNothing);
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Settings')),
      ),
    );
    await tester.pump();
    // Rebuild the underlying profile while both pages are visible.
    update.value++;
    await tester.pump(const Duration(milliseconds: 60));
    expect(arrow, findsNothing);
    await tester.pumpAndSettle();
    nav.currentState!.pop();
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      expect(arrow, findsNothing);
    }
    await tester.pumpAndSettle();
    nav.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => _profile('Other')),
    );
    await tester.pumpAndSettle();
    expect(arrow, findsOneWidget);
    await tester.tap(arrow);
    await tester.pumpAndSettle();
    expect(arrow, findsNothing);
    expect(nav.currentState!.canPop(), isFalse);
  });
}
