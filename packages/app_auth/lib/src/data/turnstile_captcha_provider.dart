import 'dart:async';
import 'dart:convert';

import 'package:app_auth/src/domain/captcha_provider.dart';
import 'package:app_core/app_core.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// [CaptchaProvider] backed by Cloudflare Turnstile in invisible mode. Each
/// call puts a 1x1, see-through web view on [_overlay], loads the Turnstile
/// script as if from [_baseUrl] (a hostname on the widget's list), waits for
/// the token and removes the view. The user sees no puzzle. Tokens are
/// single-use, so every call makes a fresh one.
class TurnstileCaptchaProvider implements CaptchaProvider {
  new({
    required this._siteKey,
    required this._baseUrl,
    required this._overlay,
    AppLogger? logger,
  }) : _log = logger ?? AppLogger('auth');

  final String _siteKey;
  final Uri _baseUrl;

  /// The app's root overlay, for example
  /// `() => navigatorKey.currentState?.overlay`.
  final OverlayState? Function() _overlay;
  final AppLogger _log;

  /// The check usually takes about a second; past this the script most likely
  /// could not load.
  static const _timeout = Duration(seconds: 15);

  @override
  Future<String> token() async {
    final overlay = _overlay();
    if (overlay == null) {
      throw const UnexpectedException('No overlay to host the CAPTCHA');
    }
    final result = Completer<String>();
    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setBackgroundColor(const Color(0x00000000));
    await controller.addJavaScriptChannel(
      'TurnstileBridge',
      onMessageReceived: (message) {
        if (result.isCompleted) return;
        final (kind, value) = parseBridgeMessage(message.message);
        if (kind == 'token' && value.isNotEmpty) {
          result.complete(value);
        } else {
          result.completeError(
            ValidationException(
              'CAPTCHA check failed ($value)',
              code: 'captcha_failed',
            ),
          );
        }
      },
    );
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: 0,
        top: 0,
        width: 1,
        height: 1,
        child: IgnorePointer(child: WebViewWidget(controller: controller)),
      ),
    );
    overlay.insert(entry);
    try {
      await controller.loadHtmlString(
        turnstileHtml(_siteKey),
        baseUrl: _baseUrl.toString(),
      );
      return await result.future.timeout(_timeout);
    } on AppException catch (e, s) {
      _log.warning('CAPTCHA check failed', e, s);
      rethrow;
    } on Object catch (e, s) {
      // A timeout, or a page that could not load.
      _log.warning('CAPTCHA check could not load', e, s);
      throw NetworkException(
        'CAPTCHA check could not load',
        cause: e,
        stackTrace: s,
      );
    } finally {
      entry.remove();
    }
  }
}

/// The page the web view loads: renders an invisible widget and posts
/// `token:<token>` or `error:<code>` to the `TurnstileBridge` channel.
@visibleForTesting
String turnstileHtml(String siteKey) =>
    '''
<!doctype html>
<html><head><meta name="viewport" content="width=device-width">
<script>
function send(m) { TurnstileBridge.postMessage(m); }
function onLoad() {
  turnstile.render('#w', {
    sitekey: ${jsonEncode(siteKey).replaceAll('<', r'\u003c')},
    size: 'invisible',
    callback: function (t) { send('token:' + t); },
    'error-callback': function (c) { send('error:' + c); return true; },
    'expired-callback': function () { send('error:expired'); },
    'timeout-callback': function () { send('error:timeout'); },
  });
}
</script>
<script src="https://challenges.cloudflare.com/turnstile/v0/api.js?onload=onLoad&render=explicit" async defer></script>
</head><body><div id="w"></div></body></html>
''';

/// Splits a bridge message into its kind (`token` or `error`) and value.
@visibleForTesting
(String, String) parseBridgeMessage(String message) {
  final i = message.indexOf(':');
  return i < 0
      ? ('error', message)
      : (message.substring(0, i), message.substring(i + 1));
}
