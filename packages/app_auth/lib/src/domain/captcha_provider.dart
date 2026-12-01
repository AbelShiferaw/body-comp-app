/// Gets a one-time CAPTCHA token for the next sign-up or sign-in request.
///
/// Supabase Auth checks the token once CAPTCHA protection is on for the
/// project. Implementations throw an `AppException`: a `NetworkException`
/// when the check could not load, a `ValidationException` with code
/// `captcha_failed` when the device did not pass.
abstract interface class CaptchaProvider {
  Future<String> token();
}
