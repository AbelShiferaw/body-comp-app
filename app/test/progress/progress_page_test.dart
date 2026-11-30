import 'package:app_auth/app_auth.dart';
import 'package:app_body/app_body.dart';
import 'package:app_ui/app_ui.dart';
import 'package:body_comp/profile/domain/profile.dart';
import 'package:body_comp/progress/progress_page.dart';
import 'package:body_mapping/fixtures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_body_renderer.dart';
import '../helpers/pump_app.dart';

void main() {
  const user = AuthUser(id: 'u1', email: 'a@b.co');
  final first = sampleTimeline.first;
  final latest = sampleTimeline.last;

  Future<void> openProgress(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('tab_progress')));
    await tester.pumpAndSettle();
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(ProgressPage)));

  Text textIn(WidgetTester tester, String key, String startsWith) =>
      tester.widget<Text>(
        find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byWidgetPredicate(
            (w) => w is Text && (w.data?.startsWith(startsWith) ?? false),
          ),
        ),
      );

  for (final brightness in Brightness.values) {
    group('Progress (${brightness.name})', () {
      setUp(() {
        TestWidgetsFlutterBinding.ensureInitialized()
                .platformDispatcher
                .platformBrightnessTestValue =
            brightness;
      });
      tearDown(
        () => TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher
            .clearPlatformBrightnessTestValue(),
      );

      testWidgets('no scans: invites the user to connect a provider', (
        tester,
      ) async {
        await tester.pumpApp(user: user);
        await openProgress(tester);
        expect(find.text('Your progress starts with a DEXA scan'), findsOne);
        expect(find.byKey(const Key('progress_connect')), findsOne);
        expect(find.byType(BodyView), findsNothing);
      });

      testWidgets('compares the first and latest scans by default', (
        tester,
      ) async {
        await tester.pumpApp(user: user, scans: sampleTimeline);
        await openProgress(tester);
        final tokens = tester.element(find.byType(ProgressPage)).tokens;

        expect(
          find.descendant(
            of: find.byType(ProgressPage),
            matching: find.byType(BodyView),
          ),
          findsOne,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('progress_from')),
            matching: find.text('Mar 14, 2026'),
          ),
          findsOne,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('progress_to')),
            matching: find.text('Nov 7, 2026'),
          ),
          findsOne,
        );

        // Less fat, less visceral fat and more lean: all good news, so all
        // colored lean, even the falling ones.
        final fatPts = (first.bodyFatPct - latest.bodyFatPct).toStringAsFixed(
          1,
        );
        expect(
          textIn(tester, 'progress_bodyFat', '−$fatPts pts').style?.color,
          tokens.lean,
        );
        expect(textIn(tester, 'progress_lean', '+').style?.color, tokens.lean);
        expect(textIn(tester, 'progress_fat', '−').style?.color, tokens.lean);
        // Pounds by default: 280 g is 0.62 lb.
        expect(
          textIn(tester, 'progress_visceral', '−0.62 lb').style?.color,
          tokens.lean,
        );
        expect(find.byKey(const Key('progress_trend')), findsOne);
        expect(find.text('Body fat, 3 scans'), findsOne);
        // Game pieces stay off in the basic look.
        expect(find.byKey(const Key('progress_milestones')), findsNothing);
        // The true change only: no exaggeration (Abel, Nov 29).
        expect(find.byKey(const Key('body_exaggerate')), findsNothing);
      });

      testWidgets('picking a scan compares it, and From stays before To', (
        tester,
      ) async {
        await tester.pumpApp(user: user, scans: sampleTimeline);
        await openProgress(tester);

        await tester.tap(find.byKey(const Key('progress_to')));
        await tester.pumpAndSettle();
        // To offers only scans after From.
        expect(find.byKey(const Key('progress_pick_sample-1')), findsNothing);
        await tester.tap(find.byKey(const Key('progress_pick_sample-2')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('progress_to')),
            matching: find.text('Jul 2, 2026'),
          ),
          findsOne,
        );

        await tester.tap(find.byKey(const Key('progress_from')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('progress_pick_sample-2')), findsNothing);
        expect(find.byKey(const Key('progress_pick_sample-3')), findsNothing);
        await tester.tapAt(const Offset(20, 20)); // Dismiss.
        await tester.pumpAndSettle();

        final view = containerOf(tester)
            .read(bodyViewControllerProvider(BodyScope.progress));
        expect(view.toId, 'sample-2');
        // Home's body is not touched.
        final home = containerOf(tester)
            .read(bodyViewControllerProvider(BodyScope.home));
        expect(home.toId, isNull);
      });
    });
  }

  testWidgets('play morphs from the earlier scan to the later one', (
    tester,
  ) async {
    final renderer = FakeBodyRenderer();
    await tester.pumpApp(user: user, scans: sampleTimeline, renderer: renderer);
    await openProgress(tester);
    // pumpApp asks for reduced motion, which skips the morph.
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();

    await tester.tap(find.byKey(const Key('progress_play')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final midway = containerOf(tester)
        .read(bodyViewControllerProvider(BodyScope.progress))
        .t;
    expect(midway, inExclusiveRange(0, 1));
    expect(find.byTooltip('Pause'), findsOne);
    await tester.pumpAndSettle();
    expect(
      containerOf(tester)
          .read(bodyViewControllerProvider(BodyScope.progress))
          .t,
      1,
    );
    expect(find.byTooltip('Play the change'), findsOne);
  });

  testWidgets('the slider scrubs the blend', (tester) async {
    await tester.pumpApp(user: user, scans: sampleTimeline);
    await openProgress(tester);
    await tester.drag(
      find.byKey(const Key('progress_slider')),
      const Offset(-2000, 0),
    );
    await tester.pumpAndSettle();
    expect(
      containerOf(tester)
          .read(bodyViewControllerProvider(BodyScope.progress))
          .t,
      0,
    );
  });

  testWidgets('metric profiles see kilograms and grams', (tester) async {
    await tester.pumpApp(
      user: user,
      scans: sampleTimeline,
      profile: completeProfile.copyWith(units: Units.metric),
    );
    await openProgress(tester);
    expect(textIn(tester, 'progress_visceral', '−280 g'), isNotNull);
    expect(textIn(tester, 'progress_lean', '+').data, endsWith(' kg'));
  });

  testWidgets('one scan: the body, and a note that comparing comes next', (
    tester,
  ) async {
    await tester.pumpApp(user: user, scans: [first]);
    await openProgress(tester);
    expect(find.byKey(const Key('progress_oneScan')), findsOne);
    expect(find.byKey(const Key('progress_from')), findsNothing);
    expect(find.byKey(const Key('progress_share')), findsNothing);
  });

  testWidgets('game mode adds the level badge and milestones', (tester) async {
    await tester.pumpApp(user: user, scans: sampleTimeline, gameMode: true);
    await openProgress(tester);
    expect(
      find.descendant(
        of: find.byType(ProgressPage),
        matching: find.byKey(const Key('home_level')),
      ),
      findsOne,
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('progress_milestones')),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('progress_list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Lean +2 lb'), findsOne);
    expect(find.text('4 DEXA scans'), findsOne);
    expect(find.text('5 of 6 reached'), findsOne);
  });

  testWidgets('share says the video export is coming', (tester) async {
    await tester.pumpApp(user: user, scans: sampleTimeline);
    await openProgress(tester);
    await tester.tap(find.byKey(const Key('progress_share')));
    await tester.pump();
    expect(find.text('Time-lapse videos are coming soon'), findsOne);
  });

  testWidgets('fits a small phone without overflow', (tester) async {
    tester.view
      ..physicalSize = const Size(360 * 3, 640 * 3)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpApp(user: user, scans: sampleTimeline, tallPhone: false);
    await openProgress(tester);
    expect(tester.takeException(), isNull);
  });
}
