/// Fokus-Timer (wie ein Pomodoro-Timer): 30, 45 oder 60 Minuten konzentriert arbeiten.
/// Das Ende wird als Mitteilung geplant, damit es auch bei geschlossener App klingelt.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services.dart';

enum FocusPhase { idle, running, paused, finished }

class FocusTimer extends ChangeNotifier {
  static const choices = [30, 45, 60];
  static const _kMinutes = 'fokus_minuten';
  static const _kEnd = 'fokus_ende';
  static const _kLeft = 'fokus_rest_sek';
  static const _kFinished = 'fokus_fertig';

  final SharedPreferences prefs;
  final DeviceServices device;

  /// Uhr (für Tests austauschbar).
  DateTime Function() clock;

  FocusTimer({required this.prefs, required this.device, DateTime Function()? clock})
      : clock = clock ?? DateTime.now;

  Timer? _tick;

  int get minutes {
    final m = prefs.getInt(_kMinutes) ?? choices.first;
    return choices.contains(m) ? m : choices.first;
  }

  DateTime? get _end => DateTime.tryParse(prefs.getString(_kEnd) ?? '');
  int? get _left => prefs.getInt(_kLeft);

  FocusPhase get phase {
    final e = _end;
    if (e != null) return clock().isBefore(e) ? FocusPhase.running : FocusPhase.finished;
    if (_left != null) return FocusPhase.paused;
    if (prefs.getBool(_kFinished) == true) return FocusPhase.finished;
    return FocusPhase.idle;
  }

  Duration get remaining {
    switch (phase) {
      case FocusPhase.running:
        return Duration(milliseconds: max(0, _end!.difference(clock()).inMilliseconds));
      case FocusPhase.paused:
        return Duration(seconds: _left!);
      case FocusPhase.finished:
        return Duration.zero;
      case FocusPhase.idle:
        return Duration(minutes: minutes);
    }
  }

  /// Anteil der verstrichenen Zeit (0 … 1) für den Fortschrittsring.
  double get progress {
    final total = Duration(minutes: minutes).inMilliseconds;
    return (1 - remaining.inMilliseconds / total).clamp(0.0, 1.0);
  }

  Future<void> setMinutes(int m) async {
    if (!choices.contains(m) || phase == FocusPhase.running || phase == FocusPhase.paused) return;
    await prefs.setInt(_kMinutes, m);
    await prefs.remove(_kFinished);
    notifyListeners();
  }

  /// Startet oder setzt nach einer Pause fort.
  Future<void> start() async {
    final p = phase;
    if (p == FocusPhase.running) return;
    final left = p == FocusPhase.paused ? Duration(seconds: _left!) : Duration(minutes: minutes);
    final end = clock().add(left);
    await prefs.setString(_kEnd, end.toIso8601String());
    await prefs.remove(_kLeft);
    await prefs.remove(_kFinished);
    await device.scheduleFocusEnd(end);
    _startTick();
    notifyListeners();
  }

  Future<void> pause() async {
    if (phase != FocusPhase.running) return;
    final left = (remaining.inMilliseconds / 1000).ceil();
    await prefs.setInt(_kLeft, max(1, left));
    await prefs.remove(_kEnd);
    await device.cancelFocusEnd();
    _stopTick();
    notifyListeners();
  }

  /// Zurück auf Anfang (auch nach „Zeit ist um“).
  Future<void> reset() async {
    for (final k in [_kEnd, _kLeft, _kFinished]) {
      await prefs.remove(k);
    }
    await device.cancelFocusEnd();
    _stopTick();
    notifyListeners();
  }

  /// Nach App-Start bzw. Rückkehr in die App: Anzeige weiterlaufen lassen.
  void resume() {
    if (phase == FocusPhase.running) {
      _startTick();
    } else {
      _check();
    }
    notifyListeners();
  }

  void _startTick() {
    _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
      _check();
      notifyListeners();
    });
  }

  void _stopTick() {
    _tick?.cancel();
    _tick = null;
  }

  /// Zeit abgelaufen: Zustand „fertig“ merken (die Mitteilung kommt vom System).
  void _check() {
    final e = _end;
    if (e != null && !clock().isBefore(e)) {
      prefs.remove(_kEnd);
      prefs.setBool(_kFinished, true);
      _stopTick();
    }
  }

  @override
  void dispose() {
    _stopTick();
    super.dispose();
  }
}

/// „29:59“
String formatCountdown(Duration d) {
  final s = (d.inMilliseconds / 1000).ceil();
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}
