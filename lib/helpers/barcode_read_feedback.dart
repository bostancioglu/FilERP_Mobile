import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

import 'barcode_reader_preferences.dart';

class BarcodeReadFeedback {
  BarcodeReadFeedback._();

  static Future<AudioPool>? _pool;

  static void play({bool? enabled}) {
    unawaited(_play(enabled));
  }

  static Future<void> _play(bool? enabled) async {
    try {
      if (!(enabled ?? await BarcodeReaderPreferences.getSoundEnabled()))
        return;
      final pool = await (_pool ??= AudioPool.createFromAsset(
        path: 'sounds/barkod_okundu.wav',
        maxPlayers: 2,
      ));
      await pool.start();
    } catch (_) {
      _pool = null;
    }
  }
}
