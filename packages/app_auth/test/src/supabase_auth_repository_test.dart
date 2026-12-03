import 'dart:convert';

import 'package:app_auth/app_auth.dart';
import 'package:app_auth/src/data/nonce.dart';
import 'package:app_core/app_core.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase/supabase.dart';

class _FakeProvider implements IdTokenProvider {
  new({this.available = true, this.error});

  final bool available;
  final Exception? error;
  int signOuts = 0;

  @override
  Future<bool> isAvailable() async {
    if (error case final Exception e) throw e;
    return available;
  }

  @override
  Future<IdTokenCredential> signIn() async {
    if (error case final Exception e) throw e;
    return const IdTokenCredential(idToken: 'token', rawNonce: 'nonce');
  }

  @override
  Future<void> signOut() async => signOuts++;
}

class _FakeCaptcha implements CaptchaProvider {
  new({this.error});

  final AppException? error;

  @override
  Future<String> token() async {
    if (error case final AppException e) throw e;
    return 'captcha-1';
  }
}

void main() {
  // Never reached: these tests stop before any network call.
  SupabaseClient client() => SupabaseClient('http://127.0.0.1:1', 'key');

  test('offers only the providers that are available', () async {
    final repo = SupabaseAuthRepository(
      client(),
      apple: _FakeProvider(available: false),
      google: _FakeProvider(),
    );
    expect(await repo.availableMethods(), {
      SignInMethod.email,
      SignInMethod.google,
    });
  });

  test('a provider that throws is hidden, not fatal', () async {
    final repo = SupabaseAuthRepository(
      client(),
      google: _FakeProvider(error: Exception('misconfigured')),
    );
    expect(await repo.availableMethods(), {SignInMethod.email});
  });

  test('a cancelled sheet surfaces as CancelledException', () async {
    final repo = SupabaseAuthRepository(
      client(),
      apple: _FakeProvider(error: const CancelledException('closed')),
    );
    await expectLater(
      repo.signInWithApple(),
      throwsA(isA<CancelledException>()),
    );
  });

  test('an unconfigured provider is a ValidationException', () async {
    await expectLater(
      SupabaseAuthRepository(client()).signInWithGoogle(),
      throwsA(isA<ValidationException>()),
    );
  });

  group('CAPTCHA', () {
    late List<Map<String, Object?>> bodies;
    SupabaseClient recording() {
      bodies = [];
      return SupabaseClient(
        'http://127.0.0.1:1',
        'key',
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
        ),
        httpClient: MockClient((request) async {
          bodies.add(jsonDecode(request.body) as Map<String, Object?>);
          return http.Response(
            jsonEncode({'error_code': 'captcha_failed', 'msg': 'no'}),
            400,
          );
        }),
      );
    }

    test('sign-up and sign-in send the token', () async {
      final repo = SupabaseAuthRepository(
        recording(),
        google: _FakeProvider(),
        captcha: _FakeCaptcha(),
      );
      for (final attempt in [
        () => repo.signUp(email: 'a@example.test', password: 'pw-123456'),
        () => repo.signInWithPassword(email: 'a@example.test', password: 'p'),
        repo.signInWithGoogle,
      ]) {
        await expectLater(
          attempt(),
          throwsA(
            isA<ValidationException>().having(
              (e) => e.code,
              'code',
              'captcha_failed',
            ),
          ),
        );
      }
      expect(bodies, hasLength(3));
      for (final body in bodies) {
        expect(body['gotrue_meta_security'], {'captcha_token': 'captcha-1'});
      }
    });

    test('a failed check stops before the request', () async {
      final repo = SupabaseAuthRepository(
        recording(),
        captcha: _FakeCaptcha(
          error: const ValidationException('no', code: 'captcha_failed'),
        ),
      );
      await expectLater(
        repo.signUp(email: 'a@example.test', password: 'pw-123456'),
        throwsA(isA<ValidationException>()),
      );
      expect(bodies, isEmpty);
    });
  });

  test('nonce hash is the SHA-256 of the raw value', () {
    // Supabase hashes the raw nonce and compares it with the token's claim.
    final nonce = newNonce();
    expect(nonce.raw, hasLength(43));
    expect(nonce.hashed, sha256.convert(utf8.encode(nonce.raw)).toString());
    expect(nonce.raw, isNot(newNonce().raw));
  });
}
