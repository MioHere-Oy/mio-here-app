part of 'miohere.dart';

extension BusinessSettings on MioHere {
  static const announcementChoices = [40, 60, 120, 300];
  static const observationChoices = [120, 300, 600];
  Future<void> loadBusinessSettings() async {
    announcementSeconds = 40;
    recentObservationSeconds = 120;
    advancedMode = (await store.getInt('business-advanced') ?? 0) == 1;
    final announce = await store.getInt('business-announcement-seconds');
    final recent = await store.getInt('business-observation-seconds');
    announcementSeconds = announcementChoices.contains(announce)
        ? announce!
        : 40;
    recentObservationSeconds = observationChoices.contains(recent)
        ? recent!
        : 120;
  }

  Future<void> setAdvancedMode(bool enabled) async {
    await store.setInt('business-advanced', enabled ? 1 : 0);
    advancedMode = enabled;
    notifyInboxState();
  }

  Future<void> setAnnouncementSeconds(int seconds) async {
    if (!advancedMode || !announcementChoices.contains(seconds)) {
      throw const FormatException(
        'Choose an available business announcement interval',
      );
    }
    await store.setInt('business-announcement-seconds', seconds);
    announcementSeconds = seconds;
    if (discovering) _repeatAnnouncement();
    notifyInboxState();
  }

  Future<void> setRecentObservationSeconds(int seconds) async {
    if (!advancedMode || !observationChoices.contains(seconds)) {
      throw const FormatException('Choose an available observation window');
    }
    await store.setInt('business-observation-seconds', seconds);
    recentObservationSeconds = seconds;
    notifyInboxState();
  }

  // Bounded jitter avoids synchronized announcements. This changes application
  // scheduling only; no radio frequency, power, modulation or mesh setting.
  Duration nextAnnouncementDelay() {
    final spread = announcementSeconds ~/ 5;
    return Duration(
      seconds: announcementSeconds - spread + _random.nextInt(spread * 2 + 1),
    );
  }
}
