import 'package:app_auth/app_auth.dart';
import 'package:app_dexa_sync/app_dexa_sync.dart';
import 'package:app_scans/app_scans.dart' show ConsentKind;
import 'package:app_ui/app_ui.dart';
import 'package:body_comp/profile/domain/profile.dart';
import 'package:body_comp/scans/scan_detail_page.dart';
import 'package:body_comp/scans/scans_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_sync.dart';
import '../helpers/pump_app.dart';
import 'fake_scans.dart';

void main() {
  const user = AuthUser(id: 'u1', email: 'a@b.co');

  FakeDexa withScans() => FakeDexa()..scans.rows.addAll(sampleScans());

  Future<FakeDexa> openScans(
    WidgetTester tester, {
    FakeDexa? dexa,
    Profile? profile,
  }) async {
    final fake = dexa ?? withScans();
    await tester.pumpApp(user: user, dexa: fake, profile: profile);
    await tester.tap(find.byKey(const Key('tab_scans')));
    await tester.pumpAndSettle();
    return fake;
  }

  Finder textIn(String key, String text) => find.descendant(
    of: find.byKey(Key(key)),
    matching: find.text(text, findRichText: true),
  );

  for (final brightness in Brightness.values) {
    group('Scans (${brightness.name})', () {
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
        await openScans(tester, dexa: FakeDexa());
        expect(find.byType(ScansPage), findsOne);
        expect(find.text('No scans yet'), findsOne);
        expect(find.byKey(const Key('scans_connect')), findsOne);
      });

      testWidgets('lists scans newest first with changes colored by meaning', (
        tester,
      ) async {
        await openScans(tester);
        final tokens = tester.element(find.byType(ScansPage)).tokens;
        expect(find.text('3 SCANS'), findsOne);

        final dates = ['Nov 9, 2026', 'Aug 20, 2026', 'May 18, 2026'];
        final tops = [
          for (final d in dates) tester.getTopLeft(find.text(d)).dy,
        ];
        expect(tops, orderedEquals([...tops]..sort()));

        // Less fat and more lean are both good news; weight is neutral.
        Color? colorOf(String key, String text) => tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(Key(key)),
                matching: find.text(text),
              ),
            )
            .style
            ?.color;
        expect(colorOf('bodyFat_scan-3', '▼ 1.3 pts'), tokens.lean);
        expect(colorOf('lean_scan-3', '▲ 2.2 lb'), tokens.lean);
        expect(colorOf('weight_scan-3', 'no change'), tokens.textSecondary);
        // The oldest scan has nothing before it to compare with.
        expect(
          find.descendant(
            of: find.byKey(const Key('bodyFat_scan-1')),
            matching: find.textContaining('pts'),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('weights follow the units setting', (tester) async {
    await openScans(
      tester,
      profile: completeProfile.copyWith(units: Units.metric),
    );
    expect(textIn('lean_scan-3', '66.0 kg'), findsOne);
    expect(textIn('lean_scan-3', '▲ 1.0 kg'), findsOne);
  });

  testWidgets('a scan opens its full numbers', (tester) async {
    await openScans(tester);
    await tester.tap(find.text('Nov 9, 2026'));
    await tester.pumpAndSettle();

    expect(find.byType(ScanDetailPage), findsOne);
    expect(find.text('Changes are since your Aug 20, 2026 scan.'), findsOne);
    expect(textIn('scan_bodyFat', '12.5 %'), findsOne);
    expect(textIn('scan_visceral', '0.66 lb'), findsOne);
    expect(textIn('scan_agRatio', '0.92'), findsOne);

    // Regions in report order, with the reported fat % or one worked out.
    final regions = find.byKey(const Key('scan_regions'));
    for (final cell in [
      'Left arm',
      'Trunk',
      'Head',
      '12.5',
      '13.9',
      '20.5',
      '66.1',
    ]) {
      expect(
        find.descendant(of: regions, matching: find.text(cell)),
        findsOne,
        reason: cell,
      );
    }
    await tester.scrollUntilVisible(find.text('1,928 kcal/day'), 200);
    expect(find.text('Total body'), findsOne);
    expect(find.text('Percentile 82'), findsOne);
    expect(find.text('Katch-McArdle'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an unreadable scan says so and can be deleted', (tester) async {
    final dexa = withScans()..scans.rows.add(unreadableScan());
    await openScans(tester, dexa: dexa);
    expect(find.text("We couldn't read this scan"), findsOne);

    await tester.tap(find.text('Oct 2, 2026'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scan_needsReview')), findsOne);
    expect(find.byKey(const Key('scan_regions')), findsNothing);

    await tester.tap(find.byKey(const Key('scan_delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('scan_confirmDelete')));
    await tester.pumpAndSettle();

    expect(dexa.scans.rows.map((s) => s.id), isNot(contains('scan-bad')));
    expect(find.byType(ScanDetailPage), findsNothing);
    expect(find.text('Scan deleted'), findsOne);
    expect(find.text('Oct 2, 2026'), findsNothing);
    expect(find.text('3 SCANS'), findsOne);
  });

  testWidgets('cancelling delete keeps the scan', (tester) async {
    final dexa = await openScans(tester);
    await tester.tap(find.text('May 18, 2026'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('scan_delete')), 200);
    await tester.tap(find.byKey(const Key('scan_delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(dexa.scans.rows, hasLength(3));
    expect(find.byType(ScanDetailPage), findsOne);
  });

  testWidgets('a linked phone imports new scans on refresh', (tester) async {
    final dexa = FakeDexa()
      ..consents.granted.add(ConsentKind.healthData)
      ..tokenOnPhone = true
      ..connection = ProviderConnection(
        id: 'conn-1',
        provider: DexaProvider.bodyspec,
        status: ConnectionStatus.active,
        linkedAt: DateTime.utc(2026, 11),
        externalSubject: 'bs-1',
      );
    await openScans(tester, dexa: dexa);
    expect(find.text('No scans yet'), findsOne);

    await tester.tap(find.byKey(const Key('scans_refresh')));
    await tester.pumpAndSettle();
    expect(find.text('2 new scans'), findsOne);
    expect(find.text('2 SCANS'), findsOne);
  });

  testWidgets('fits a small phone without overflow', (tester) async {
    tester.view
      ..physicalSize = const Size(375 * 2, 667 * 2)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final dexa = withScans();
    await tester.pumpApp(user: user, dexa: dexa, tallPhone: false);
    await tester.tap(find.byKey(const Key('tab_scans')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nov 9, 2026'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
