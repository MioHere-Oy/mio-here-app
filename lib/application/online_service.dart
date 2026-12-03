import 'dart:async';
import 'dart:io';

enum OnlineFailure { connection, timeout, unavailable, certificate }

class OnlineServiceException implements Exception {
  const OnlineServiceException(this.failure);
  final OnlineFailure failure;
}

/// Classify transport errors at the HTTPS boundary, never at the radio boundary.
Future<T> onlineRequest<T>(Future<T> Function() request) async {
  try {
    return await request();
  } on SocketException {
    throw const OnlineServiceException(OnlineFailure.connection);
  } on TimeoutException {
    throw const OnlineServiceException(OnlineFailure.timeout);
  } on HandshakeException {
    throw const OnlineServiceException(OnlineFailure.certificate);
  } on HttpException {
    throw const OnlineServiceException(OnlineFailure.unavailable);
  }
}
