import 'package:app_auth/app_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

/// Overrides [provider] with a repository made again whenever the signed-in
/// user changes.
///
/// Everything that reads the repository (scans, measurements, consents)
/// then reloads after a sign-out and sign-in, instead of showing the
/// previous account's rows until the next Refresh.
Override perUser<T>(Provider<T> provider, T Function() create) =>
    provider.overrideWith((ref) {
      ref.watch(authUserProvider.select((u) => u.value?.id));
      return create();
    });
