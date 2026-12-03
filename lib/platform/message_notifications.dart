import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

int messageNotificationId(String conversation) {
  final bytes = sha256.convert(utf8.encode(conversation)).bytes;
  return 1000 + ((bytes[0] << 16) | (bytes[1] << 8) | bytes[2]);
}

class MessageNotifications {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;
  void Function(String)? _open;
  bool _finnish = false;
  bool _requested = false;
  bool get supported => Platform.isAndroid || Platform.isIOS;
  String get channelName => _finnish ? 'Radioviestit' : 'Radio messages';

  Future<void> initialize({
    required void Function(String) onOpen,
    required bool finnish,
  }) {
    _open = onOpen;
    _finnish = finnish;
    return _ready ??= _initialize();
  }

  Future<void> _initialize() async {
    if (!supported) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_radio_notification'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        if (response.payload != null) _open?.call(response.payload!);
      },
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          AndroidNotificationChannel(
            'miohere_messages_v1',
            channelName,
            importance: Importance.high,
            playSound: true,
            enableVibration: true,
          ),
        );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final payload = launch?.notificationResponse?.payload;
    if (launch?.didNotificationLaunchApp == true && payload != null) {
      _open?.call(payload);
    }
  }

  Future<bool> requestPermission({bool explicit = false}) async {
    if (!supported) return false;
    await _ready;
    if (_requested && !explicit) return false;
    _requested = true;
    if (Platform.isAndroid) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ??
          false;
    }
    return await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, badge: true, sound: true) ??
        false;
  }

  Future<void> show({
    required String conversation,
    required String body,
    required int unread,
  }) async {
    if (!supported) return;
    await _ready;
    await _plugin.show(
      id: messageNotificationId(conversation),
      title: 'MioHere',
      body: body,
      payload: conversation,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'miohere_messages_v1',
          channelName,
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
          onlyAlertOnce: false,
          visibility: NotificationVisibility.private,
          category: AndroidNotificationCategory.message,
          autoCancel: true,
          number: unread,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBanner: true,
          presentList: true,
          presentSound: true,
          presentBadge: true,
          badgeNumber: unread,
          threadIdentifier: conversation,
        ),
      ),
    );
  }

  Future<void> openSettings() async {
    if (!supported) return;
    await _ready;
    if (Platform.isAndroid) {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.openAppNotificationSettings();
    } else {
      await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.openAppNotificationSettings();
    }
  }
}
