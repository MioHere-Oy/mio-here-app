import 'dart:io';
import 'package:flutter/services.dart';

class BackgroundRadioSession {
  static const channel = MethodChannel('miohere/radio-session');
  static String language = 'en';
  static Future<void> openNotificationSettings() async {
    if (Platform.isAndroid) {
      await channel.invokeMethod<void>('notificationSettings');
    }
  }

  static Future<bool> start() async {
    if (!Platform.isAndroid) return false;
    return await channel.invokeMethod<bool>('start', {
          'text': language == 'fi'
              ? 'Radio yhdistetty. Vastaanotto jatkuu taustalla.'
              : 'Radio connected. Receiving while MioHere runs in the background.',
        }) ??
        false;
  }

  static Future<void> stop() async {
    if (Platform.isAndroid) await channel.invokeMethod<void>('stop');
  }
}
