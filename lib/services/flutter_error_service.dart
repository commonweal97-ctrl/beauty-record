import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

/// Сервис отправки Flutter-ошибок на backend (POST /api/js-error).
///
/// Паттерн Б-Рощи: свой канал ошибок (js_errors + /api/js-error) —
/// дополнительно к Crashlytics/Sentry, видно в /admin/system-health.
///
/// Fire-and-forget: не блокирует UI, ошибки отправки игнорируются.
class FlutterErrorService {
  static const String _baseUrl =
      'https://xn--80ane1al0e.xn--80abvyjk6cts.xn--p1ai';

  /// Отправить ошибку на backend.
  ///
  /// [error] — текст ошибки (обязателен).
  /// [stack] — stack trace (опционально).
  /// [reason] — контекст (например, 'FlutterError').
  /// [pageUrl] — экран/URL (опционально).
  static Future<void> report(
    String error, {
    String? stack,
    String? reason,
    String? pageUrl,
  }) async {
    try {
      final trimmed = error.trim();
      if (trimmed.isEmpty) return;

      await http
          .post(
            Uri.parse('$_baseUrl/api/js-error'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'error': trimmed.length > 2000 ? trimmed.substring(0, 2000) : trimmed,
              'stack': stack != null && stack.length > 5000
                  ? stack.substring(0, 5000)
                  : (stack ?? ''),
              'reason': reason ?? '',
              'page_url': pageUrl ?? '',
              'platform': 'flutter',
            }),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // Fire-and-forget: не ломаем приложение из-за ошибки отправки.
    }
  }
}
