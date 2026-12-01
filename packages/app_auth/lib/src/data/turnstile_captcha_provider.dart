import 'dart:async';

import 'package:app_auth/src/domain/captcha_provider.dart';
import 'package:app_core/app_core.dart';
import 'package:cloudflare_turnstile/cloudflare_turnstile.dart';

/// [CaptchaProvider] backed by Cloudflare Turnstile in invisible mode: a
/// hidden web view solves the check in the background, so the user sees no
/// puzzle. Each call makes a fresh token, because tokens are single-use.
class TurnstileCaptchaProvider implements CaptchaProvider {
  new({required this._siteKey, required this._baseUrl, AppLogger? logger})
    : _log = logger ?? AppLogger('auth');

  final String _siteKey;
  final Uri _baseUrl;
  final AppLogger _log;

  /// The hidden check usually takes about a second; past this the page most
  /// likely could not load.
  static const _timeout = Duration(seconds: 15);

  @override
  Future<String> token() => guard(() async {
    final turnstile = CloudflareTurnstile.invisible(
      siteKey: _siteKey,
      baseUrl: _baseUrl.toString(),
    );
    try {
      final token = await turnstile.getToken().timeout(_timeout);
      if (token == null || token.isEmpty) {
        throw const ValidationException(
          'CAPTCHA token expired',
          code: 'captcha_failed',
        );
      }
      return token;
    } finally {
      await turnstile.dispose();
    }
  }, map: _mapError);

  AppException? _mapError(Object error, StackTrace stackTrace) {
    if (error is AppException) return null;
    _log.warning('CAPTCHA check failed', error, stackTrace);
    return switch (error) {
      TurnstileException() => ValidationException(
        'CAPTCHA check failed',
        code: 'captcha_failed',
        cause: error,
        stackTrace: stackTrace,
      ),
      // A timeout or a page that failed to load.
      _ => NetworkException(
        'CAPTCHA check could not load',
        cause: error,
        stackTrace: stackTrace,
      ),
    };
  }
}
