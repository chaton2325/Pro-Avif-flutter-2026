import 'package:flutter/material.dart';

/// Couleurs du module « Accès & permissions ». Le violet est réservé au module lui-même
/// (bandeau, boutons) ; chaque application garde ensuite UNE couleur partout (pastilles,
/// badges, interrupteurs) pour qu'on la reconnaisse d'un coup d'œil.
class AccessColors {
  AccessColors._();

  static const violet = Color(0xFF5B3CC4);
  static const violetDark = Color(0xFF43299A);
  static const violetTint = Color(0xFFEEEAFB);

  static const ink = Color(0xFF16201A);
  static const muted = Color(0xFF5B665F);
  static const border = Color(0xFFE1E6E1);
  static const surface = Color(0xFFF7F8F6);
  static const switchOff = Color(0xFFC3CBC5);

  static const grantBg = Color(0xFFE8F1EA);
  static const grantFg = Color(0xFF1F6B3A);
  static const revokeBg = Color(0xFFFBEDED);
  static const revokeFg = Color(0xFF9B1C1C);
  static const sensitiveBg = Color(0xFFFFF1E4);
  static const sensitiveFg = Color(0xFF8A3A00);

  static AppPalette app(String appId) => _apps[appId] ?? _apps['admin']!;

  static const Map<String, AppPalette> _apps = {
    'pesees': AppPalette(Color(0xFF2457A6), Color(0xFFE7EEF9), Color(0xFF1B4482), Icons.monitor_weight_rounded),
    'rj': AppPalette(Color(0xFFB4540F), Color(0xFFFDEEE1), Color(0xFF8A3A00), Icons.assignment_rounded),
    'usine': AppPalette(Color(0xFF1F6B3A), Color(0xFFE8F1EA), Color(0xFF15502B), Icons.factory_rounded),
    'stock': AppPalette(Color(0xFF0E7490), Color(0xFFE0F2F7), Color(0xFF0B4F63), Icons.inventory_2_rounded),
    'admin': AppPalette(Color(0xFF3D4842), Color(0xFFECEFEC), Color(0xFF16201A), Icons.admin_panel_settings_rounded),
  };
}

class AppPalette {
  final Color color;
  final Color tint;
  final Color ink;
  final IconData icon;
  const AppPalette(this.color, this.tint, this.ink, this.icon);
}
