import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'online_service.dart';

/// User-facing recovery text. Raw exceptions stay in diagnostic output.
String userError(Object error) {
  debugPrint('MioHere operation failed: $error');
  if (error is OnlineServiceException) {
    return switch (error.failure) {
      OnlineFailure.connection =>
        'This action needs internet. Reconnect to Wi-Fi or mobile data and try again. Radio messages and offline maps remain available.',
      OnlineFailure.timeout =>
        'The online service did not respond in time. Try again when you have internet. Your saved data is kept.',
      OnlineFailure.unavailable =>
        'The online service is temporarily unavailable. Try again later. Your saved data is kept.',
      OnlineFailure.certificate =>
        'A secure connection to the service could not be verified. Try again later. Your saved data is kept.',
    };
  }
  final text = error.toString().toLowerCase();
  const validationMessages = {
    'Check the radio’s subscription slots, key and clock, then retry.',
    'Update the radio firmware to configure mesh forwarding',
    'Connect an authorized radio before changing business settings',
    'The radio could not save or confirm these business settings. Reconnect and try again.',
    'Choose business routing values within the allowed ranges',
    'The radio reconnected but restart could not be confirmed. Try again.',
    'The radio identity could not be confirmed after restart. Select your radio again.',
    'Update the radio firmware to protect Tag privacy',
    'Restore the device issuance information before using Tag channels',
    'Write a reason or select a preset',
    'Keep the reason within 500 characters',
    'Enter latitude ±90 and longitude ±180, separated by a comma',
    'That tag already exists',
    'The radio has not switched to this firmware version. Keep it powered and retry the update.',
    'Update the radio firmware to use the Tag heatmap',
    'Enter a category of 1–32 characters',
    'Choose up to four public tags',
    'Choose at least one public tag',
    'Connect a radio first',
    'Discover a matching device first',
    'Start listening to this Tag channel first',
    'Confirm the institution key first',
    'The institution identity is expired or not yet valid',
    'Firmware ZIP is too large',
  };
  final detail = error is FormatException
      ? error.message
      : error is StateError
      ? error.message.toString()
      : '';
  const directMessages = {
    'This node has not shared private messaging details yet',
    'Connect the radio used for this private conversation',
    'Connect your radio before starting a private conversation',
    'Stop ignoring this node before sending a private message',
    'Use up to 16 memo tags, each within 32 characters',
    'Node details are not available yet',
    'Use 1–160 UTF-8 bytes without null characters',
    'This message is too long to retry again. Send a shorter message.',
    'Send this text as a new message',
  };
  if (directMessages.contains(detail)) return detail;
  if (text.contains('conflicting private message contact prefix') ||
      text.contains('conflicting node identity')) {
    return 'These node details are ambiguous. Reconnect your radio and try again.';
  }
  const recoveryMessages = {
    'Use a recovery-file password of at least 12 characters',
    'The password is incorrect or the recovery file is damaged',
    'Choose a recovery credential for this radio',
    'The recovery response does not match this radio',
    'The radio could not complete device recovery. Reconnect and try again.',
    'Device recovery is temporarily unavailable. Please try again later.',
    'The recovery service could not authorize this request. Check your credential and try again.',
    'The recovery credential could not be revoked. Try again.',
    'Update the radio firmware to restore device issuance information',
  };
  if (recoveryMessages.contains(detail)) return detail;
  if (text.contains('recovery vault') || text.contains('recovery-vault')) {
    return 'Saved recovery credentials are unavailable. Import your exported credential or try again.';
  }
  if (text.contains('recovery')) {
    return 'The recovery file or response could not be verified. Check the file and try again.';
  }
  if (validationMessages.contains(detail)) return detail;
  if (text.contains('business settings reply')) {
    return 'The radio could not save or confirm these business settings. Reconnect and try again.';
  }

  if (text.contains('use 1–16 letters, digits or separated hyphens')) {
    return 'Use 1–16 letters, digits or separated hyphens';
  }
  if (text.contains('no free channel slot')) {
    return 'The radio has no room for another channel. Leave a channel you no longer need, then try again.';
  }
  if (text.contains('rejected the message')) {
    return 'The radio could not send this message. Reconnect and try again. Your draft has been kept.';
  }
  if (text.contains('firmware update was interrupted') ||
      (text.contains('dfu') && text.contains('abort'))) {
    return 'The update was interrupted. Keep the radio powered and try again.';
  }
  if (text.contains('firmware update server is unavailable')) {
    return 'Firmware updates are temporarily unavailable. Please try again later.';
  }
  if (text.contains('createbond') ||
      text.contains('bondstate') ||
      text.contains('pairing') ||
      text.contains('authentication')) {
    return 'Could not pair with the radio. Press RST once on the radio, then choose Pair again in Radio actions. No pairing code is needed.';
  }
  if (text.contains('remote_user_terminated_connection')) {
    return 'The radio ended the connection. Keep it nearby and reconnect. If pairing has changed, choose Pair again in Radio actions.';
  }
  if (text.contains('location')) {
    if (text.contains('permission')) {
      return 'Allow location access to calculate an approximate area. Your accurate position is not shared.';
    }
    if (text.contains('enable') || text.contains('disabled')) {
      return 'Turn on phone location services, then refresh your approximate area.';
    }
    if (text.contains('fix') || text.contains('timeout')) {
      return 'Could not find your approximate area. Try again outdoors. You can still view the heatmap.';
    }
  }
  if (text.contains('permission') || text.contains('unauthorized')) {
    return 'Permission is needed. Allow Bluetooth or file access in your phone settings, then try again.';
  }
  if (text.contains('bluetooth') &&
      (text.contains('off') || text.contains('disabled'))) {
    return 'Bluetooth is off. Turn it on in your phone settings, then try again.';
  }
  if (error is TimeoutException ||
      text.contains('timeout') ||
      text.contains('timed out') ||
      text.contains('gatt') ||
      text.contains('connection_failed_establishment') ||
      text.contains('unknown_hci_error') ||
      text.contains('disconnected') ||
      text.contains('not connected')) {
    return 'The radio did not respond. Keep it nearby and powered on, then reconnect and try again.';
  }
  if (error is SocketException ||
      text.contains('handshake') ||
      text.contains('http') ||
      text.contains('network')) {
    return 'Could not reach the server. Check your internet connection and try again.';
  }
  if (text.contains('signature') ||
      text.contains('checksum') ||
      text.contains('digest')) {
    return 'This file could not be verified. Download a new copy from a trusted source and try again.';
  }
  if (text.contains('hardware') ||
      text.contains('radio changed') ||
      text.contains('identity')) {
    return 'This update does not match the connected radio. Select the correct radio and its firmware package.';
  }
  if (error is FormatException ||
      text.contains('invalid') ||
      text.contains('unsupported') ||
      text.contains('corrupt')) {
    return 'This file or value could not be read. Check the format and try again.';
  }
  if (text.contains('storage') ||
      text.contains('no space') ||
      text.contains('disk full')) {
    return 'There is not enough storage. Free some space and try again.';
  }
  return 'Could not complete this action. Please try again.';
}
