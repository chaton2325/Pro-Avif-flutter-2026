import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/fridge_drawing.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_fridge_history_screen.dart';
import 'stock_fridge_reading_screen.dart';
import 'stock_location_form_screen.dart';

/// « Frigos pour vaccins » (maquette écran 19) : chaque frigo dessiné avec le relevé du jour,
/// le relevé de 22h à saisir, l'export WhatsApp en texte classique, et les lots à vérifier
/// après un écart de température.
class StockFridgesScreen extends StatefulWidget {
  final bool isAdmin;

  const StockFridgesScreen({super.key, this.isAdmin = false});

  @override
  State<StockFridgesScreen> createState() => _StockFridgesScreenState();
}

class _StockFridgesScreenState extends State<StockFridgesScreen> {
  final _api = StockService.instance;
  final _iso = DateFormat('yyyy-MM-dd');
  DateTime _date = DateTime.now();
  List<Fridge>? _fridges;
  String? _error;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Recherche par nom du frigo ou du magasin où il est rangé.
  bool _matches(Fridge f) {
    final q = stockFold(_search.text.trim());
    if (q.isEmpty) return true;
    return stockFold(f.name).contains(q) || stockFold(f.location.parentName ?? '').contains(q);
  }

  bool get _canEnter => widget.isAdmin || PermissionService.instance.can('stock.temperatures');
  bool get _isToday => _iso.format(_date) == _iso.format(DateTime.now());

  /// Créer un frigo : réservé au paramétrage (stock.parametrer) ou à l'administrateur.
  bool get _canSetup => widget.isAdmin || PermissionService.instance.can('stock.parametrer');

  /// Un frigo se range toujours dans un magasin : il en faut au moins un.
  Future<void> _addFridge() async {
    try {
      final places = await runBlocking(context, () => _api.locations(type: 'magasin'));
      if (!mounted) return;
      final stores = places.where((l) => l.isActive).toList();
      if (stores.isEmpty) {
        stockSnack(context, "Créez d'abord un magasin : un frigo se range toujours dans un magasin.");
        return;
      }
      final saved = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (_) => StockLocationFormScreen(magasins: stores, initialType: 'frigo'),
        ),
      );
      if (saved == null || !mounted) return;
      stockSnack(context, saved == 'frigo' ? 'Frigo créé' : 'Magasin créé', ok: true);
      _load();
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final f = await _api.fridges(_iso.format(_date));
      if (mounted) {
        setState(() {
          _fridges = f;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _showDay(DateTime d) {
    setState(() {
      _date = d;
      _fridges = null;
    });
    _load();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now(),
      helpText: 'Relevé du',
    );
    if (d != null && mounted) _showDay(d);
  }

  /// Horaire le plus courant des frigos (pour « Horaire relevé : 22h »).
  String get _hour {
    final counts = <String, int>{};
    for (final f in _fridges ?? <Fridge>[]) {
      counts[f.hour] = (counts[f.hour] ?? 0) + 1;
    }
    if (counts.isEmpty) return '22:00';
    return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  Future<void> _enter() async {
    final outOfRange = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => StockFridgeReadingScreen(date: _date, fridges: _fridges ?? []),
      ),
    );
    if (outOfRange == null || !mounted) return;
    await _load();
    if (!mounted) return;
    final share = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(
          outOfRange.isEmpty ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
          color: outOfRange.isEmpty ? StockColors.ok : StockColors.warn,
          size: 40,
        ),
        title: Text(outOfRange.isEmpty ? 'Relevé enregistré' : 'Relevé enregistré : écart de température'),
        content: Text(
          outOfRange.isEmpty
              ? 'Tous les frigos relevés sont dans leur plage. Envoyer le relevé sur WhatsApp ?'
              : 'Hors plage : ${outOfRange.join(', ')}.\nLeurs vaccins sont marqués « à vérifier » : ils ne '
                    "seront pas livrés tant que vous n'avez pas confirmé qu'ils sont bons.\n\n"
                    'Envoyer le relevé sur WhatsApp ?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Plus tard')),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1FA855)),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.send_rounded, size: 18),
            label: const Text('WhatsApp'),
          ),
        ],
      ),
    );
    if (share == true) _shareWhatsApp();
  }

  /// Message texte classique (pas une image), au format de la fiche du client.
  void _shareWhatsApp() {
    final fridges = _fridges ?? [];
    if (!fridges.any((f) => f.day != null)) {
      stockSnack(context, 'Aucun relevé ce jour-là à envoyer');
      return;
    }
    SharePlus.instance.share(ShareParams(text: fridgeWhatsAppText(fridges)));
  }

  Future<void> _checkLots(Fridge f) async {
    List<Map<String, dynamic>> lots;
    try {
      lots = await runBlocking(context, () => _api.lotsToCheck(f.id));
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
      return;
    }
    if (!mounted) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${f.name} : lots à vérifier', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text(
                "Après l'écart de température, contrôlez ces vaccins. S'ils sont bons, confirmez : ils "
                'pourront de nouveau être livrés.',
                style: TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.35),
              ),
              const SizedBox(height: 12),
              for (final l in lots)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Text('💉', style: TextStyle(fontSize: 20)),
                  title: Text('${l['itemName']} · lot ${l['lotNumber']}'),
                  subtitle: Text(
                    '${stockQty((l['quantity'] as num).toDouble())} ${l['unit'] ?? ''}'
                    '${l['toCheckReason'] != null ? '\n${l['toCheckReason']}' : ''}',
                  ),
                ),
              if (lots.isEmpty) const Text('Plus aucun lot à vérifier.'),
              const SizedBox(height: 12),
              if (lots.isNotEmpty && _canEnter)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: StockColors.ok,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.verified_rounded),
                  label: const Text('Vérifiés : ils sont bons'),
                ),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final n = await runBlocking(context, () => _api.confirmLots(f.id));
      if (!mounted) return;
      stockSnack(context, '$n lot(s) de nouveau livrable(s)', ok: true);
      _load();
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _openHistory(Fridge f) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StockFridgeHistoryScreen(
          fridge: f,
          canEnter: _canEnter,
          canMove: widget.isAdmin || PermissionService.instance.can('stock.deplacer'),
        ),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final fridges = _fridges;
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: StockColors.tealDark,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Frigos pour vaccins', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text(
              fridges == null
                  ? 'Stock matériel'
                  : 'Stock matériel · ${fridges.length} frigo${fridges.length > 1 ? 's' : ''}',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(tooltip: 'Changer de jour', icon: const Icon(Icons.calendar_month_rounded), onPressed: _pickDate),
        ],
      ),
      bottomNavigationBar: fridges == null || fridges.isEmpty ? null : _bottomBar(fridges),
      floatingActionButton: _canSetup && fridges != null
          ? FloatingActionButton.extended(
              backgroundColor: StockColors.tealDark,
              foregroundColor: Colors.white,
              onPressed: _addFridge,
              icon: const Icon(Icons.kitchen_rounded),
              label: const Text('Ajouter un frigo', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFF9B1C1C)),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                  ],
                ),
              ),
            )
          : fridges == null
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : RefreshIndicator(
              color: StockColors.teal,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
                children: fridges.isEmpty
                    ? [_empty()]
                    : [
                        _header(fridges),
                        ..._alerts(fridges),
                        stockSearchField(_search, 'Rechercher un frigo (ou son magasin)', () => setState(() {})),
                        const SizedBox(height: 14),
                        if (fridges.where(_matches).isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 30),
                            child: Text(
                              'Aucun frigo ne correspond à « ${_search.text.trim()} ».',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: StockColors.muted),
                            ),
                          )
                        else
                          _grid(fridges.where(_matches).toList()),
                      ],
              ),
            ),
    );
  }

  Widget _bottomBar(List<Fridge> fridges) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF1FA855),
                side: const BorderSide(color: Color(0xFF1FA855)),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: _shareWhatsApp,
              icon: const Icon(Icons.send_rounded, size: 18),
              label: const Text('WhatsApp'),
            ),
          ),
          if (_canEnter) ...[
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: StockColors.teal,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: _enter,
                icon: const Icon(Icons.add_rounded),
                label: Text(
                  fridges.every((f) => f.day != null) ? 'Corriger le relevé' : 'Relevé de ${fridgeHour(_hour)}',
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _empty() => Padding(
    padding: const EdgeInsets.only(top: 60),
    child: Text(
      _canSetup ? 'Aucun frigo.\nTouchez « Ajouter un frigo » pour en créer un.' : 'Aucun frigo pour le moment.',
      textAlign: TextAlign.center,
      style: const TextStyle(color: StockColors.muted, height: 1.4),
    ),
  );

  Widget _header(List<Fridge> fridges) {
    final done = fridges.where((f) => f.day != null).toList();
    final by = done.map((f) => f.day!.by).toSet().join(', ');
    final day = _isToday ? "aujourd'hui" : DateFormat('dd/MM/yyyy').format(_date);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: StockColors.border),
      ),
      child: Row(
        children: [
          const Icon(Icons.schedule_rounded, color: StockColors.teal),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Horaire relevé : ${fridgeHour(_hour)} · $day',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  done.isEmpty
                      ? 'Relevé pas encore fait'
                      : done.length < fridges.length
                      ? '${done.length}/${fridges.length} frigos relevés · par $by'
                      : 'Fait par $by',
                  style: TextStyle(fontSize: 12.5, color: done.isEmpty ? StockColors.warn : StockColors.muted),
                ),
              ],
            ),
          ),
          if (!_isToday) TextButton(onPressed: () => _showDay(DateTime.now()), child: const Text("Aujourd'hui")),
        ],
      ),
    );
  }

  List<Widget> _alerts(List<Fridge> fridges) => [
    for (final f in fridges.where((f) => f.toCheckCount > 0))
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
        decoration: BoxDecoration(
          color: StockColors.warnTint,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFF1D28F)),
        ),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: StockColors.warn),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${f.name} : ${f.toCheckCount} lot${f.toCheckCount > 1 ? 's' : ''} à vérifier avant livraison',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF6B4A06)),
              ),
            ),
            TextButton(onPressed: () => _checkLots(f), child: const Text('Vérifier')),
          ],
        ),
      ),
  ];

  Widget _grid(List<Fridge> fridges) => LayoutBuilder(
    builder: (context, c) {
      final cols = c.maxWidth > 560 ? 3 : 2;
      final w = (c.maxWidth - (cols - 1) * 14) / cols;
      return Wrap(
        spacing: 14,
        runSpacing: 18,
        children: [
          for (final f in fridges)
            SizedBox(
              width: w,
              child: Column(
                children: [
                  FridgeDrawing(fridge: f, reading: f.day, onTap: () => _openHistory(f)),
                  const SizedBox(height: 6),
                  Text(
                    '${stockQty(f.tempMin)} – ${stockQty(f.tempMax)} °C',
                    style: const TextStyle(fontSize: 12, color: StockColors.muted, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  _statusTag(f),
                  if (f.location.parentName != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        f.location.parentName!,
                        style: const TextStyle(fontSize: 11, color: StockColors.muted),
                      ),
                    ),
                ],
              ),
            ),
        ],
      );
    },
  );

  Widget _statusTag(Fridge f) {
    final r = f.day;
    if (r == null) {
      return const StockTag('PAS DE RELEVÉ', background: Color(0xFFF0F2EF), foreground: StockColors.muted);
    }
    return switch (r.status) {
      'too_cold' => const StockTag('TROP FROID', background: StockColors.warnTint, foreground: StockColors.warn),
      'too_hot' => const StockTag('TROP CHAUD', background: StockColors.warnTint, foreground: StockColors.warn),
      _ => const StockTag('✓ DANS LA PLAGE', background: StockColors.okTint, foreground: StockColors.ok),
    };
  }
}
