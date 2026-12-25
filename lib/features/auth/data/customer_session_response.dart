import 'dart:io';

import 'package:dio/dio.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';

/// Maps the native API response into the session stored by TokenVault.
/// CookieAuthMiddleware moves the refresh token out of the JSON body.
LoginResponse decodeCustomerSession(
  Response<Map<String, dynamic>> response, {
  bool allowChallenge = false,
}) {
  try {
    final origin = response.requestOptions.uri;
    if (origin.scheme != 'https' || response.realUri.origin != origin.origin) {
      throw const FormatException();
    }
    final data = response.data!;
    final session = LoginResponse.fromJson(data);
    if (allowChallenge &&
        session.requires2fa &&
        session.accessToken.isEmpty &&
        session.refreshToken.isEmpty) {
      return session;
    }
    if (session.requires2fa || session.accessToken.trim().isEmpty) {
      throw const FormatException();
    }

    final cookies = response.headers['set-cookie'] ?? const <String>[];
    final matching = cookies.where(
      (line) => line.split('=').first.trim() == 'scripe_refresh_token',
    );
    if (matching.isEmpty && session.refreshToken.trim().isNotEmpty) {
      return session;
    }

    final cookie = Cookie.fromSetCookieValue(matching.single);
    if (!cookie.httpOnly ||
        !cookie.secure ||
        (cookie.maxAge != null && cookie.maxAge! <= 0) ||
        (cookie.maxAge == null &&
            cookie.expires?.isAfter(DateTime.now()) == false)) {
      throw const FormatException();
    }
    final token = Uri.decodeComponent(cookie.value);
    if (token.trim().isEmpty ||
        (session.refreshToken.isNotEmpty && session.refreshToken != token)) {
      throw const FormatException();
    }
    return LoginResponse.fromJson({...data, 'refreshToken': token});
  } catch (_) {
    // Parse errors can include the input. Never attach session data to diagnostics.
    throw const ServerException(
      debugMessage: 'Invalid customer session response',
    );
  }
}
