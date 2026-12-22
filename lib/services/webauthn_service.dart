import 'package:flutter/services.dart';
import 'api_service.dart';

/// WebAuthn (passkey / FIDO2) на клиенте — через platform channels.
///
/// Backend: /api/biometric/* (web-auth/webauthn-lib 5.3.9, 6 маршрутов).
/// Platform channel: com.beautyrosha/webauthn (iOS ASAuthorization, Android CredentialManager).
///
/// Формат (backend):
///   register-challenge → {challenge: {challenge, rp, user, pubKeyCredParams, ...}}
///   register           → {credential: {id, rawId, type, response: {clientDataJSON, attestationObject}}}
///   login-challenge    → {challenge: {challenge, rpId, allowCredentials, ...}}
///   login              → {credential: {id, rawId, type, response: {authenticatorData, signature, userHandle, clientDataJSON}}}
class WebAuthnService {
  static const MethodChannel _channel = MethodChannel('com.beautyrosha/webauthn');

  /// Регистрация passkey (WebAuthn).
  ///
  /// [userId] — ID пользователя (для challenge).
  /// Возвращает `{success, ...}`.
  static Future<Map<String, dynamic>> register({required int userId}) async {
    try {
      // 1. Получить challenge с сервера.
      final challengeRes = await ApiService.post(
        '/api/biometric/register-challenge',
        {'user_id': userId},
      );
      if (challengeRes['success'] != true) {
        return {'success': false, 'message': challengeRes['message'] ?? 'Ошибка challenge'};
      }

      // 2. Platform channel — нативная регистрация (ASAuthorization / CredentialManager).
      final options = challengeRes['challenge'] as Map<String, dynamic>? ?? {};
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'register',
        {'options': options},
      );
      if (result == null) {
        return {'success': false, 'message': 'Регистрация отменена'};
      }

      // 3. Отправить credential на сервер.
      final registerRes = await ApiService.post(
        '/api/biometric/register',
        {'credential': Map<String, dynamic>.from(result)},
      );
      return Map<String, dynamic>.from(registerRes);
    } on PlatformException catch (e) {
      return {'success': false, 'message': 'WebAuthn: ${e.message ?? e.code}'};
    } catch (e) {
      return {'success': false, 'message': 'WebAuthn: $e'};
    }
  }

  /// Вход по passkey (WebAuthn).
  static Future<Map<String, dynamic>> login({required int userId}) async {
    try {
      // 1. Получить challenge.
      final challengeRes = await ApiService.post(
        '/api/biometric/login-challenge',
        {'user_id': userId},
      );
      if (challengeRes['success'] != true) {
        return {'success': false, 'message': challengeRes['message'] ?? 'Ошибка challenge'};
      }

      // 2. Platform channel — нативный вход.
      final options = challengeRes['challenge'] as Map<String, dynamic>? ?? {};
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'login',
        {'options': options},
      );
      if (result == null) {
        return {'success': false, 'message': 'Вход отменён'};
      }

      // 3. Отправить credential на сервер.
      final loginRes = await ApiService.post(
        '/api/biometric/login',
        {'credential': Map<String, dynamic>.from(result)},
      );
      return Map<String, dynamic>.from(loginRes);
    } on PlatformException catch (e) {
      return {'success': false, 'message': 'WebAuthn: ${e.message ?? e.code}'};
    } catch (e) {
      return {'success': false, 'message': 'WebAuthn: $e'};
    }
  }

  /// Статус WebAuthn (есть ли зарегистрированный passkey).
  static Future<Map<String, dynamic>> status() async {
    final res = await ApiService.get('/api/biometric/status');
    return Map<String, dynamic>.from(res);
  }

  /// Удалить passkey (unregister).
  static Future<Map<String, dynamic>> unregister() async {
    final res = await ApiService.post('/api/biometric/unregister', {});
    return Map<String, dynamic>.from(res);
  }
}
