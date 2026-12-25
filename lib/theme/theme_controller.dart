import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/barcode_reader_preferences.dart';

enum AnimationMode {
  automatic('Otomatik'),
  on('Açık'),
  off('Kapalı');

  const AnimationMode(this.label);
  final String label;
}

enum ErpDesign {
  classic('Klasik'),
  modern('Modern'),
  atlas('Atlas'),
  pusula('Pusula');

  const ErpDesign(this.title);
  final String title;
  bool get isWorkspace => this == atlas || this == pusula;
}

final animationsEnabled = ValueNotifier<bool>(true);
final designNotifier = ValueNotifier<ErpDesign>(ErpDesign.classic);
final themeNotifier = ValueNotifier<ThemeMode>(ThemeMode.light);

class ThemeController {
  static final animationMode = ValueNotifier(AnimationMode.automatic);
  static bool _automaticAnimations = true;

  static void _applyMode(AnimationMode mode) {
    animationsEnabled.value = switch (mode) {
      AnimationMode.automatic => _automaticAnimations,
      AnimationMode.on => true,
      AnimationMode.off => false,
    };
    animationMode.value = mode;
  }

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    // Use hardware identity only. Scanner input mode is a separate preference.
    final device = await BarcodeReaderPreferences.load();
    _automaticAnimations = !device.isM3 && !device.isUrovo;
    _applyMode(switch (prefs.getBool('erp_animations')) {
      null => AnimationMode.automatic,
      true => AnimationMode.on,
      false => AnimationMode.off,
    });
    final name = prefs.getString('erp_design');
    designNotifier.value =
        ErpDesign.values.where((d) => d.name == name).firstOrNull ??
            ErpDesign.classic;
    themeNotifier.value = switch (prefs.getString('erp_brightness')) {
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light
    };
  }

  static Future<void> setAnimations(bool enabled) =>
      setAnimationMode(enabled ? AnimationMode.on : AnimationMode.off);

  static Future<void> setAnimationMode(AnimationMode mode) async {
    _applyMode(mode);
    final prefs = await SharedPreferences.getInstance();
    if (mode == AnimationMode.automatic) {
      await prefs.remove('erp_animations');
    } else {
      await prefs.setBool('erp_animations', mode == AnimationMode.on);
    }
  }

  static Future<void> setDesign(ErpDesign design) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('erp_design', design.name);
    designNotifier.value = design;
  }

  static Future<void> setMode(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('erp_brightness', mode.name);
    themeNotifier.value = mode;
  }
}
