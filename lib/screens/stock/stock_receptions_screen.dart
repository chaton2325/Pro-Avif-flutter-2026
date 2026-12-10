import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_entries_screen.dart';
import 'stock_reception_detail_screen.dart';
import 'stock_reception_form_screen.dart';

/// Réceptions (maquette écran 17) : à valider (de la plus ancienne à la plus récente), refusées
/// (à corriger par le magasinier) et validées. Le magasinier en saisit de nouvelles
/// (stock.receptionner) ; le comptable les valide ou les refuse (stock.valider_reception).
class StockReceptionsScreen extends StatefulWidget {
  final bool isAdmin;

  const StockReceptionsScreen({super.key, this.isAdmin = false});

  @override
  State<StockReceptionsScreen> createState() => _StockReceptionsScreenState();
}

class _StockReceptionsScreenState extends State<StockReceptionsScreen> with SingleTickerProviderStateMixin {
  static const _statuses = ['pending', 'refused', 'validated'];
  static const _page = 30;
  final _api = StockService.instance;
  late final TabController _tabs = TabController(length: 3, vsync: this);
  final Map<String, List<StockReception>> _items = {};
  final Map<String, int> _totals = {};
  Map<String, int> _counts = {};
  final Set<String> _loadingMore = {};
  String? _error;

  bool get _canReceive => widget.isAdmin || PermissionService.instance.can('stock.receptionner');
  bool get _canValidate => widget.isAdmin || PermissionService.instance.can('stock.valider_reception');

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    try {
      final res = await Future.wait(_statuses.map((s) => _api.receptions(s, limit: _page)));
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < _statuses.length; i++) {
          final (total, counts, items) = res[i];
          _items[_statuses[i]] = items;
          _totals[_statuses[i]] = total;
          _counts = counts;
        }
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _more(String status) async {
    if (_loadingMore.contains(status)) return; // pas de double chargement
    setState(() => _loadingMore.add(status));
    try {
      final (total, counts, items) = await _api.receptions(status, skip: _items[status]!.length, limit: _page);
      if (mounted) {
        setState(() {
          _items[status]!.addAll(items);
          _totals[status] = total;
          _counts = counts;
        });
      }
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _loadingMore.remove(status));
    }
  }

  Future<void> _new() async {
    final saved = await Navigator.push<StockReception>(
      context,
      MaterialPageRoute(builder: (_) => const StockReceptionFormScreen()),
    );
    if (saved == null || !mounted) return;
    stockSnack(context, 'Réception ${saved.number} envoyée pour validation', ok: true);
    _tabs.animateTo(0);
    _loadAll();
  }

  Future<void> _open(StockReception r) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            StockReceptionDetailScreen(receptionId: r.id, canValidate: _canValidate, canReceive: _canReceive),
      ),
    );
    if (changed == true && mounted) _loadAll();
  }

  @override
  Widget build(BuildContext context) {
    String tab(String label, String s) => _counts[s] == null ? label : '$label (${_counts[s]})';
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: StockColors.tealDark,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Réceptions fournisseurs', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text(
              _canValidate ? 'Stock matériel · validation' : 'Stock matériel',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Historique des entrées',
            icon: const Icon(Icons.history_rounded),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StockEntriesScreen())),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700),
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: tab('En attente de validation', 'pending')),
            Tab(text: tab('Refusées, à corriger', 'refused')),
            Tab(text: tab('Validées', 'validated')),
          ],
        ),
      ),
      floatingActionButton: _canReceive
          ? FloatingActionButton.extended(
              backgroundColor: StockColors.teal,
              foregroundColor: Colors.white,
              onPressed: _new,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Saisir une livraison reçue', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _loadAll, child: const Text('Réessayer')),
                ],
              ),
            )
          : _items.isEmpty
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : TabBarView(controller: _tabs, children: [for (final s in _statuses) _list(s)]),
    );
  }

  Widget _list(String status) {
    final items = _items[status] ?? [];
    final empty = switch (status) {
      'pending' => 'Aucune réception en attente.',
      'refused' => 'Aucune réception refusée.',
      _ => 'Aucune réception validée.',
    };
    // Une phrase simple, en haut de chaque onglet, qui dit quoi faire.
    final hint = switch (status) {
      'pending' when _canValidate && items.isNotEmpty =>
        'Touchez une réception pour vérifier ce qui a été reçu, puis la valider (le stock augmente) ou la refuser.',
      'pending' when items.isNotEmpty =>
        'Ces réceptions attendent le comptable. Le stock augmentera quand elles seront validées.',
      'refused' when _canReceive && items.isNotEmpty =>
        'Le comptable a refusé ces réceptions. Touchez-en une pour lire le motif, corriger et renvoyer.',
      'validated' when items.isNotEmpty => 'Ces livraisons sont entrées dans le stock.',
      _ => null,
    };
    return RefreshIndicator(
      color: StockColors.teal,
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
        children: [
          if (status == 'pending' && _canReceive) _howItWorks(),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(hint, style: const TextStyle(fontSize: 13, color: StockColors.muted, height: 1.35)),
            ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 60),
              child: Text(
                empty,
                textAlign: TextAlign.center,
                style: const TextStyle(color: StockColors.muted),
              ),
            ),
          for (final r in items) _card(r),
          if (items.length < (_totals[status] ?? 0))
            Center(
              child: OutlinedButton.icon(
                onPressed: _loadingMore.contains(status) ? null : () => _more(status),
                icon: _loadingMore.contains(status)
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: StockColors.teal),
                      )
                    : const Icon(Icons.expand_more_rounded),
                label: Text('Voir plus (${(_totals[status] ?? 0) - items.length})'),
              ),
            ),
        ],
      ),
    );
  }

  /// Les 3 étapes d'une réception, expliquées simplement, avec le bouton pour commencer.
  Widget _howItWorks() {
    Widget step(String n, String title, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 13,
            backgroundColor: StockColors.teal,
            child: Text(
              n,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$title\n',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  TextSpan(
                    text: text,
                    style: const TextStyle(color: StockColors.muted),
                  ),
                ],
              ),
              style: const TextStyle(fontSize: 13, height: 1.35),
            ),
          ),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: StockColors.teal, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'UNE LIVRAISON EST ARRIVÉE ?',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: .5, color: StockColors.teal),
          ),
          const SizedBox(height: 10),
          step('1', 'Vous comptez ce qui est arrivé', 'Chaque produit, avec son n° de lot et où vous le rangez.'),
          step('2', 'Le comptable vérifie', 'Il valide ou refuse (avec un motif) votre saisie.'),
          step('3', 'Le stock augmente', 'Seulement une fois la réception validée.'),
          const SizedBox(height: 4),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: StockColors.teal,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _new,
            icon: const Icon(Icons.inventory_rounded),
            label: const Text('Saisir une livraison reçue', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _card(StockReception r) {
    final fmt = DateFormat('dd/MM HH:mm');
    final (tag, bg, fg) = switch (r.status) {
      'validated' => ('VALIDÉE', StockColors.okTint, StockColors.ok),
      'refused' => ('REFUSÉE', const Color(0xFFFBE9E9), const Color(0xFF9B1C1C)),
      _ => ('EN ATTENTE', StockColors.warnTint, StockColors.warn),
    };
    final sub = switch (r.status) {
      'validated' =>
        'validée${r.validatedAt == null ? '' : ' le ${fmt.format(r.validatedAt!)}'} par ${r.validatedBy ?? '?'}',
      'refused' => 'refusée par ${r.refusedBy ?? '?'} · motif : « ${r.refuseReason ?? ''} »',
      _ =>
        '${r.lines.length} lot${r.lines.length > 1 ? 's' : ''} · ${r.locations.join(', ')} · par ${r.createdBy}'
            '${r.createdAt == null ? '' : ' · ${fmt.format(r.createdAt!)}'}',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _open(r),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: StockColors.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: StockColors.muted),
                      ),
                      if (r.gapsCount > 0 && r.pending)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '${r.gapsCount} écart(s) avec le bon',
                            style: const TextStyle(fontSize: 12, color: StockColors.warn, fontWeight: FontWeight.w700),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                StockTag(tag, background: bg, foreground: fg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
