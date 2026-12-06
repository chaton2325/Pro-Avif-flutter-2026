import 'package:flutter/material.dart';

/// Couleurs du module « Stock matériel ». Bleu canard (froid, vaccins) : distinct du vert
/// de l'usine, de l'orange du rapport journalier, du bleu des pesées et du violet de la
/// console Accès.
class StockColors {
  StockColors._();

  static const teal = Color(0xFF0E7490);
  static const tealDark = Color(0xFF0B4F63);
  static const tealTint = Color(0xFFE0F2F7);

  static const ink = Color(0xFF14232A);
  static const muted = Color(0xFF5A6A70);
  static const border = Color(0xFFDCE6E9);
  static const surface = Color(0xFFF5F8F9);

  static const ok = Color(0xFF1F6B3A);
  static const okTint = Color(0xFFE8F1EA);
  static const warn = Color(0xFFA8720C);
  static const warnTint = Color(0xFFFDF1DA);

  static const headerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [tealDark, teal],
  );
}
