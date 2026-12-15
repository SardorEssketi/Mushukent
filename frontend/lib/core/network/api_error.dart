import 'package:dio/dio.dart';

enum ApiFailureKind {
  validation,
  unauthorized,
  forbidden,
  notFound,
  conflict,
  server,
  network,
  parse,
  unknown,
}

class MushukistanApiException implements Exception {
  const MushukistanApiException({
    required this.kind,
    required this.code,
    required this.message,
    this.statusCode,
    this.details,
    Duration? retryAfter,
  }) : serverRetryAfter = retryAfter;

  final ApiFailureKind kind;
  final int? statusCode;
  final String code;
  final String message;
  final Object? details;

  /// The server's `Retry-After` as sent, e.g. up to an hour for the Forum topic cap (UX-14).
  final Duration? serverRetryAfter;

  /// Server-suggested wait before retrying (`Retry-After`), when it sent one, at most
  /// 5 minutes: the wait used for automatic retries and countdowns.
  Duration? get retryAfter {
    final wait = serverRetryAfter;
    if (wait == null) return null;
    return wait > _maxRetryAfter ? _maxRetryAfter : wait;
  }

  static const _maxRetryAfter = Duration(minutes: 5);

  /// The server is overloaded or rate-limits this client (429, or 503 SERVICE_BUSY): wait and
  /// retry automatically instead of offering an immediate manual retry.
  bool get isBusy =>
      statusCode == 429 || (statusCode == 503 && code == 'SERVICE_BUSY');

  /// Parses a `Retry-After` value given in seconds (the API never sends an HTTP date).
  static Duration? parseRetryAfter(String? value) {
    final seconds = int.tryParse(value?.trim() ?? '');
    if (seconds == null || seconds < 0) return null;
    return Duration(seconds: seconds);
  }

  bool get isRetryable =>
      kind == ApiFailureKind.network || kind == ApiFailureKind.server;

  /// ACCOUNT_DISABLED because a moderator suspended the account (QA P9): the server says so in
  /// `details.reason`. A deleted account has no reason.
  bool get isAccountSuspended {
    final value = details;
    return code == 'ACCOUNT_DISABLED' &&
        value is Map &&
        value['reason'] == 'suspended';
  }

  bool get isSessionInvalid =>
      kind == ApiFailureKind.unauthorized ||
      kind == ApiFailureKind.notFound ||
      (kind == ApiFailureKind.forbidden && code == 'ACCOUNT_DISABLED');

  String get userMessage {
    switch (code) {
      case 'GOOGLE_IDENTITY_CONFLICT':
        return 'That Google account can’t be used here. Try the Google account '
            'previously used for this Mushukistan account or contact support.';
      case 'GOOGLE_PASSWORD_REQUIRED':
        return 'Confirm your Mushukistan password to continue.';
      case 'GOOGLE_ACCOUNT_UNVERIFIED':
        return 'Sign in with email and password to finish email verification first. '
            'If you did not create this account, contact support.';
      case 'INVALID_GOOGLE_TOKEN':
      case 'GOOGLE_EMAIL_MISSING':
        return 'Could not verify this Google account. Try again.';
      case 'LEGAL_ACCEPTANCE_REQUIRED':
        return 'Review the Terms of Service and Privacy Policy to continue.';
      case 'INVALID_CREDENTIALS':
        return 'Email or password is incorrect.';
      case 'EMAIL_ALREADY_EXISTS':
        return 'If you already have an account, sign in. Otherwise, check your inbox.';
      default:
        if (code.startsWith('GOOGLE_')) {
          return 'Could not verify this Google account. Try again.';
        }
        return message.trim().isEmpty ? 'Request failed.' : message;
    }
  }

  factory MushukistanApiException.fromEnvelope(
    Object? raw, {
    int? statusCode,
    Duration? retryAfter,
  }) {
    if (statusCode == 413) {
      return const MushukistanApiException(
        kind: ApiFailureKind.validation,
        statusCode: 413,
        code: 'PAYLOAD_TOO_LARGE',
        message: 'The selected image is too large. Choose a smaller photo.',
      );
    }

    if (raw is Map) {
      final error = raw['error'];
      if (error is Map) {
        final code = _readString(error['code']) ?? _fallbackCode(statusCode);
        final message = _readString(error['message']) ?? 'Request failed.';
        final details = error['details'];
        return MushukistanApiException(
          kind: _kindForStatus(statusCode, code),
          statusCode: statusCode,
          code: code,
          message: message,
          details: details,
          retryAfter: retryAfter,
        );
      }
      final code = _fallbackCode(statusCode);
      return MushukistanApiException(
        kind: _kindForStatus(statusCode, code),
        statusCode: statusCode,
        code: code,
        message: 'Request failed.',
        details: raw,
        retryAfter: retryAfter,
      );
    }

    return MushukistanApiException(
      kind: _kindForStatus(statusCode, _fallbackCode(statusCode)),
      statusCode: statusCode,
      code: _fallbackCode(statusCode),
      message: 'Request failed.',
      details: raw,
      retryAfter: retryAfter,
    );
  }

  factory MushukistanApiException.fromDioException(DioException error) {
    final statusCode = error.response?.statusCode;
    if (_isNetworkFailure(error.type)) {
      return MushukistanApiException(
        kind: ApiFailureKind.network,
        statusCode: statusCode,
        code: 'NETWORK_ERROR',
        message: 'Network request failed.',
        details: null,
      );
    }
    final responseData = error.response?.data;
    if (responseData != null) {
      return MushukistanApiException.fromEnvelope(responseData,
          statusCode: statusCode,
          retryAfter:
              parseRetryAfter(error.response?.headers.value('retry-after')));
    }
    return MushukistanApiException(
      kind: _kindForStatus(statusCode, _fallbackCode(statusCode)),
      statusCode: statusCode,
      code: _fallbackCode(statusCode),
      message: 'Request failed.',
      details: null,
    );
  }

  static ApiFailureKind _kindForStatus(int? statusCode, String code) {
    switch (statusCode) {
      case 400:
      case 413:
      case 422:
        return ApiFailureKind.validation;
      case 401:
        return ApiFailureKind.unauthorized;
      case 403:
        return ApiFailureKind.forbidden;
      case 404:
        return ApiFailureKind.notFound;
      case 409:
        return ApiFailureKind.conflict;
      default:
        if (statusCode != null && statusCode >= 500) {
          return ApiFailureKind.server;
        }
        if (code == 'VALIDATION_ERROR') {
          return ApiFailureKind.validation;
        }
        return ApiFailureKind.unknown;
    }
  }

  static String _fallbackCode(int? statusCode) {
    switch (statusCode) {
      case 400:
        return 'VALIDATION_ERROR';
      case 413:
        return 'PAYLOAD_TOO_LARGE';
      case 422:
        return 'VALIDATION_ERROR';
      case 401:
        return 'UNAUTHORIZED';
      case 403:
        return 'FORBIDDEN';
      case 404:
        return 'NOT_FOUND';
      case 409:
        return 'CONFLICT';
      default:
        return 'REQUEST_FAILED';
    }
  }

  static String? _readString(Object? value) {
    if (value is String) {
      return value;
    }
    return null;
  }

  static bool _isNetworkFailure(DioExceptionType type) {
    return switch (type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.transformTimeout ||
      DioExceptionType.cancel ||
      DioExceptionType.connectionError ||
      DioExceptionType.unknown =>
        true,
      DioExceptionType.badCertificate || DioExceptionType.badResponse => false,
    };
  }

  @override
  String toString() => 'MushukistanApiException($code, $message)';
}
