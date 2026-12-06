import 'package:flutter/material.dart';
import '../models/access.dart';
import '../models/farm.dart';
import '../models/usine.dart';
import '../utils/access_colors.dart';

/// Pastille d'une application (Pesées, Rapport, Usine, Admin) dans sa couleur.
class AccessAppPill extends StatelessWidget {
  final String appId;
  final String label;
  const AccessAppPill({super.key, required this.appId, required this.label});

  @override
  Widget build(BuildContext context) {
    final p = AccessColors.app(appId);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: p.tint, borderRadius: BorderRadius.circular(999)),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.ink),
      ),
    );
  }
}

/// Marque un élément repris automatiquement de l'application (rôle, affectation, exception).
class AccessAutoBadge extends StatelessWidget {
  final String label;
  const AccessAutoBadge({super.key, this.label = 'AUTO'});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(color: AccessColors.violetTint, borderRadius: BorderRadius.circular(999)),
    child: Text(
      label,
      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AccessColors.violetDark),
    ),
  );
}

/// Bandeau d'information (fond violet clair) en tête d'une section.
class AccessInfoBanner extends StatelessWidget {
  final String text;
  final IconData icon;
  const AccessInfoBanner({super.key, required this.text, this.icon = Icons.info_outline_rounded});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: AccessColors.violetTint, borderRadius: BorderRadius.circular(12)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AccessColors.violetDark),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: const TextStyle(fontSize: 13, color: AccessColors.violetDark, height: 1.35)),
        ),
      ],
    ),
  );
}

class AccessSensitiveBadge extends StatelessWidget {
  const AccessSensitiveBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(color: AccessColors.sensitiveBg, borderRadius: BorderRadius.circular(999)),
    child: const Text(
      'SENSIBLE',
      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AccessColors.sensitiveFg),
    ),
  );
}

/// Carte blanche arrondie utilisée par toutes les sections du module.
class AccessCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const AccessCard({super.key, required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      boxShadow: const [BoxShadow(color: Color(0x0F16201A), blurRadius: 2, offset: Offset(0, 1))],
    ),
    child: child,
  );
}

class AccessInitials extends StatelessWidget {
  final String text;
  final Color background;
  final Color foreground;
  final double size;
  final bool round;
  const AccessInitials({
    super.key,
    required this.text,
    required this.background,
    required this.foreground,
    this.size = 42,
    this.round = false,
  });

  static String of(String name) {
    final parts = name.trim().split(RegExp(r'[\s._\-]+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, parts.first.length >= 2 ? 2 : 1).toUpperCase();
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: background,
      shape: round ? BoxShape.circle : BoxShape.rectangle,
      borderRadius: round ? null : BorderRadius.circular(12),
    ),
    child: Text(
      of(text),
      style: TextStyle(color: foreground, fontWeight: FontWeight.w800, fontSize: size * 0.34),
    ),
  );
}

/// Interrupteur coloré dans la couleur de l'application.
class AccessSwitchRow extends StatelessWidget {
  final PermissionDef perm;
  final bool value;
  final ValueChanged<bool>? onChanged; // null = lecture seule
  const AccessSwitchRow({super.key, required this.perm, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final p = AccessColors.app(perm.app);
    return InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFF1F3F0))),
        ),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(perm.label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    if (perm.sensitive) const AccessSensitiveBadge(),
                  ],
                ),
              ),
            ),
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: Colors.white,
              activeTrackColor: p.color,
              inactiveThumbColor: Colors.white,
              inactiveTrackColor: AccessColors.switchOff,
              trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
            ),
          ],
        ),
      ),
    );
  }
}

/// Choix du périmètre d'une affectation : tout, ou une sélection de fermes / d'usines.
class AccessScopeEditor extends StatelessWidget {
  final AccessScope scope;
  final List<Farm> farms;
  final List<Usine> usines;
  final bool showFarms;
  final bool showUsines;
  final ValueChanged<AccessScope> onChanged;

  const AccessScopeEditor({
    super.key,
    required this.scope,
    required this.farms,
    required this.usines,
    required this.onChanged,
    this.showFarms = true,
    this.showUsines = true,
  });

  @override
  Widget build(BuildContext context) {
    Widget chips<T>(
      List<T> items,
      String Function(T) id,
      String Function(T) label,
      List<String> selected,
      AccessScope Function(List<String>) build,
    ) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: items.map((it) {
          final on = selected.contains(id(it));
          return FilterChip(
            label: Text(label(it)),
            selected: on,
            selectedColor: AccessColors.violetTint,
            checkmarkColor: AccessColors.violetDark,
            labelStyle: TextStyle(
              color: on ? AccessColors.violetDark : AccessColors.ink,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
            ),
            onSelected: (v) {
              final next = List<String>.from(selected);
              v ? next.add(id(it)) : next.remove(id(it));
              onChanged(build(next));
            },
          );
        }).toList(),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: scope.all,
          activeThumbColor: Colors.white,
          activeTrackColor: AccessColors.violet,
          title: const Text('Toutes les fermes et usines', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('Y compris celles créées plus tard'),
          onChanged: (v) => onChanged(AccessScope(all: v, farmIds: scope.farmIds, usineIds: scope.usineIds)),
        ),
        if (!scope.all && showFarms && farms.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Text(
            'Fermes',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AccessColors.muted),
          ),
          const SizedBox(height: 6),
          chips<Farm>(
            farms,
            (f) => f.id ?? '',
            (f) => f.name,
            scope.farmIds,
            (ids) => AccessScope(farmIds: ids, usineIds: scope.usineIds),
          ),
        ],
        if (!scope.all && showUsines && usines.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text(
            'Usines',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AccessColors.muted),
          ),
          const SizedBox(height: 6),
          chips<Usine>(
            usines,
            (u) => u.id ?? '',
            (u) => u.name,
            scope.usineIds,
            (ids) => AccessScope(farmIds: scope.farmIds, usineIds: ids),
          ),
        ],
      ],
    );
  }
}

/// Libellé court d'un périmètre (« Toutes », « Bandjoun SEMTO, Koutaba 01 »…).
String accessScopeLabel(AccessScope s, List<Farm> farms, List<Usine> usines) {
  if (s.all) return 'Toutes fermes et usines';
  final names = <String>[
    ...s.farmIds.map((id) => farms.where((f) => f.id == id).map((f) => f.name).firstOrNull ?? 'Ferme supprimée'),
    ...s.usineIds.map((id) => usines.where((u) => u.id == id).map((u) => u.name).firstOrNull ?? 'Usine supprimée'),
  ];
  return names.isEmpty ? 'Aucun périmètre' : names.join(', ');
}

/// Ferme la fenêtre / feuille UNE seule fois : un double appui pendant l'animation de
/// fermeture fermerait sinon l'écran situé dessous.
void popOnce<T>(BuildContext context, [T? result]) {
  if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop<T>(context, result);
}

void accessSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: error ? AccessColors.revokeFg : AccessColors.ink,
      behavior: SnackBarBehavior.floating,
    ),
  );
}

/// Badge « BETA ? » du module Accès & permissions : le « ? » pulse doucement pour attirer
/// l'œil ; un appui explique que c'est une version d'essai.
class AccessBetaBadge extends StatefulWidget {
  /// true sur fond violet (en-tête de la console), false sur fond blanc (carte d'accueil).
  final bool onDark;
  const AccessBetaBadge({super.key, this.onDark = false});

  @override
  State<AccessBetaBadge> createState() => _AccessBetaBadgeState();
}

class _AccessBetaBadgeState extends State<AccessBetaBadge> with SingleTickerProviderStateMixin {
  static const _amber = Color(0xFFF2A100);
  static const _amberInk = Color(0xFF5C3B00);
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: "Version d'essai : en savoir plus",
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showAccessBetaInfo(context),
        child: Padding(
          padding: const EdgeInsets.all(4), // zone de toucher un peu plus grande
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: widget.onDark ? Colors.white : _amber.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: _amber, width: 1.2),
                ),
                child: Text(
                  'BETA',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1,
                    color: widget.onDark ? AccessColors.violetDark : _amberInk,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              AnimatedBuilder(
                animation: _pulse,
                builder: (_, child) {
                  final t = Curves.easeInOut.transform(_pulse.value);
                  return Transform.scale(
                    scale: 1 + 0.14 * t,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: _amber.withValues(alpha: 0.25 + 0.45 * t),
                            blurRadius: 4 + 8 * t,
                            spreadRadius: 1 + 2 * t,
                          ),
                        ],
                      ),
                      child: child,
                    ),
                  );
                },
                child: const CircleAvatar(
                  radius: 10,
                  backgroundColor: _amber,
                  child: Text(
                    '?',
                    style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Explication de la version d'essai du module Accès & permissions.
Future<void> showAccessBetaInfo(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    icon: const CircleAvatar(
      radius: 24,
      backgroundColor: Color(0xFFFFF1D6),
      child: Icon(Icons.science_outlined, color: Color(0xFF8A5A00), size: 26),
    ),
    title: const Text("Version d'essai (BETA)", textAlign: TextAlign.center),
    content: const SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "La fenêtre « Accès & permissions » est une version d'essai, mise en service pour améliorer "
            "la gestion des accès de toutes les applis (pesées, rapport journalier, usine).",
            style: TextStyle(height: 1.4),
          ),
          SizedBox(height: 12),
          _BetaPoint(
            icon: Icons.check_circle_outline_rounded,
            text: 'Elle fonctionne : les rôles, affectations et exceptions que vous enregistrez sont bien appliqués.',
          ),
          _BetaPoint(
            icon: Icons.auto_fix_high_rounded,
            text: "Elle va encore évoluer : présentation, libellés, nouvelles options selon vos retours.",
          ),
          _BetaPoint(
            icon: Icons.fact_check_outlined,
            text: 'Vérifiez le résultat sur un compte (permissions effectives) après un changement important.',
          ),
          _BetaPoint(
            icon: Icons.campaign_outlined,
            text: "Quelque chose d'incorrect, de manquant ou de peu clair ? Signalez-le pour qu'on l'améliore.",
          ),
        ],
      ),
    ),
    actions: [
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: AccessColors.violet),
        onPressed: () => popOnce(ctx),
        child: const Text("J'ai compris"),
      ),
    ],
  ),
);

class _BetaPoint extends StatelessWidget {
  final IconData icon;
  final String text;
  const _BetaPoint({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AccessColors.violet),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13.5, height: 1.35))),
      ],
    ),
  );
}
