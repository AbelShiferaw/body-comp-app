import 'package:app_auth/app_auth.dart';
import 'package:app_scans/app_scans.dart';
import 'package:body_comp/app/per_user.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_auth_repository.dart';
import '../helpers/fake_sync.dart';

void main() {
  test('signing in as someone else reloads scans', () async {
    final auth = FakeAuthRepository(user: const AuthUser(id: 'a'));
    // Like RLS: each user only sees their own rows.
    final rows = {
      'a': [
        syntheticScan(
          id: 'a1',
          providerScanId: 'pa1',
          scannedAt: DateTime.utc(2026, 3),
        ),
      ],
      'user-1': <Scan>[],
    };
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        perUser(
          scanRepositoryProvider,
          () =>
              FakeScanRepository()
                ..rows.addAll(rows[auth.currentUser?.id] ?? []),
        ),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(scansProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(authUserProvider.future);

    expect((await container.read(scansProvider.future)).map((s) => s.id), [
      'a1',
    ]);

    await auth.signOut();
    await auth.signInWithPassword(email: 'b@example.com', password: 'pw');
    await container.pump();
    expect(await container.read(scansProvider.future), isEmpty);
  });
}
