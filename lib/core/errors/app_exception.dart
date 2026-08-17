sealed class AppException implements Exception {
  const AppException({this.code, this.debugMessage});
  final String? code;
  final String? debugMessage;
}

class NetworkException extends AppException {
  const NetworkException({super.code, super.debugMessage});
}

class TimeoutException extends AppException {
  const TimeoutException({super.code, super.debugMessage});
}

class UnauthorizedException extends AppException {
  const UnauthorizedException({super.code, super.debugMessage});
}

class ForbiddenException extends AppException {
  const ForbiddenException({super.code, super.debugMessage});
}

class ValidationException extends AppException {
  const ValidationException({
    required this.fieldErrors,
    super.code,
    super.debugMessage,
  });
  final Map<String, List<String>> fieldErrors;
}

class ConflictException extends AppException {
  const ConflictException({super.code, super.debugMessage});
}

class ServerException extends AppException {
  const ServerException({super.code, super.debugMessage});
}

class StorageException extends AppException {
  const StorageException({super.code, super.debugMessage});
}

class UnknownException extends AppException {
  const UnknownException({super.code, super.debugMessage});
}
