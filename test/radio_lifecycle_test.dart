import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/platform/radio_lifecycle.dart';

void main() {
  test(
    'resident receiver continues on lock/background but stops on detach',
    () async {
      final radio = Radio()..backgroundReception = true;
      final lifecycle = RadioLifecycle(
        radio,
        onError: (_) => fail('Unexpected error'),
      );
      lifecycle.didChangeAppLifecycleState(AppLifecycleState.hidden);
      lifecycle.didChangeAppLifecycleState(AppLifecycleState.paused);
      lifecycle.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(radio.events, isEmpty);
      lifecycle.didChangeAppLifecycleState(AppLifecycleState.detached);
      await Future<void>.delayed(Duration.zero);
      expect(radio.events, ['pause', 'disconnect']);
    },
  );
  test(
    'backgrounding pauses before disconnecting and only resumes on foreground',
    () async {
      final radio = Radio(), errors = <Object>[];
      final lifecycle = RadioLifecycle(radio, onError: errors.add);
      lifecycle.didChangeAppLifecycleState(AppLifecycleState.inactive);
      expect(radio.events, isEmpty);
      lifecycle.didChangeAppLifecycleState(AppLifecycleState.hidden);
      lifecycle.didChangeAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(Duration.zero);
      expect(radio.events, ['pause', 'disconnect']);
      lifecycle.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(Duration.zero);
      expect(radio.events, ['pause', 'disconnect', 'resume']);
      expect(errors, isEmpty);
    },
  );
  test(
    'OS pairing pauses reception without aborting the in-progress connection',
    () async {
      final radio = Radio()..connecting = true;
      final lifecycle = RadioLifecycle(
        radio,
        onError: (_) {
          fail('Unexpected error');
        },
      );
      lifecycle.didChangeAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(Duration.zero);
      expect(radio.events, ['pause']);
      lifecycle.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(Duration.zero);
      expect(radio.events, ['pause', 'resume']);
    },
  );
}

class Radio implements ForegroundRadio {
  @override
  bool backgroundReception = false;
  @override
  bool connecting = false;
  final events = <String>[];
  @override
  void pauseReception() {
    events.add('pause');
  }

  @override
  Future<void> resumeReception() async {
    events.add('resume');
  }

  @override
  Future<void> disconnect() async {
    events.add('disconnect');
  }
}
