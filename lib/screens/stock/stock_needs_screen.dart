import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/farm.dart';
import '../../models/stock.dart';
import '../../services/mongo_service.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_need_edit_screen.dart';

/// Listes des besoins (M7) : brouillons (magasinier, stock.besoins), envoyées — à valider par
/// la direction (stock.besoins.valider) — et validées (référence pour la commande).
class StockNeedsScreen extends StatefulWidget {
  final bool isAdmin;

  const StockNeedsScreen({super.key, this.isAdmin = false});

  @override
  State<StockNeedsScreen> createState() => _StockNeedsScreenState();
}

class _StockNeedsScreenState extends State<StockNeedsScreen> with SingleTickerProviderStateMixin {
  static const _statuses = ['draft', 'sent', 'validated'];
  static const _page = 30;
  final _api = StockService.instance;
  late final TabController _tabs = TabController(length: 3, vsync: this, initialIndex: _canValidate ? 1 : 0);
  final Map<String, List<StockNeed>> _items = {};
  final Map<String, int> _totals = {};
  Map<String, int> _counts = {};
  final Set<String> _loadingMore = {};
  String? _error;

  bool get _canPrepare => widget.isAdmin || PermissionService.instance.can('stock.besoins');
  bool get _canValidate => widget.isAdmin || PermissionService.instance.can('stock.besoins.valider');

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
      final res = await Future.wait(_statuses.map((s) => _api.needs(status: s, limit: _page)));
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
      final (total, counts, items) = await _api.needs(status: status, skip: _items[status]!.length, limit: _page);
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
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const StockNeedEditScreen()));
    if (changed == true && mounted) _loadAll();
  }

  Future<void> _open(StockNeed n) async {
    bool? changed;
    if (n.draft && _canPrepare) {
      try {
        final full = await runBlocking(context, () => _api.need(n.id));
        if (!mounted) return;
        changed = await Navigator.push<bool>(
          context,
          MaterialPageRoute(builder: (_) => StockNeedEditScreen(need: full)),
        );
      } catch (e) {
        if (mounted) stockSnack(context, e.toString());
        return;
      }
    } else {
      changed = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => StockNeedDetailScreen(
            needId: n.id,
            canValidate: _canValidate,
            canDeliver: _canValidate || widget.isAdmin || PermissionService.instance.can('stock.livrer'),
          ),
        ),
      );
    }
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
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Besoins', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text('Listes des besoins du magasin', style: TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700),
          tabs: [
            Tab(text: tab('Brouillons', 'draft')),
            Tab(text: tab('À valider', 'sent')),
            Tab(text: tab('Validées', 'validated')),
          ],
        ),
      ),
      floatingActionButton: _canPrepare
          ? FloatingActionButton.extended(
              backgroundColor: StockColors.teal,
              foregroundColor: Colors.white,
              onPressed: _new,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Nouvelle liste'),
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
      'draft' => 'Aucun brouillon.',
      'sent' => 'Aucune liste à valider.',
      _ => 'Aucune liste validée.',
    };
    return RefreshIndicator(
      color: StockColors.teal,
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
        children: [
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 60),
              child: Text(
                empty,
                textAlign: TextAlign.center,
                style: const TextStyle(color: StockColors.muted),
              ),
            ),
          for (final n in items) _card(n),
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

  Widget _card(StockNeed n) {
    final fmt = DateFormat('dd/MM HH:mm');
    final (tag, bg, fg) = switch (n.status) {
      'validated' => ('VALIDÉE', StockColors.okTint, StockColors.ok),
      'sent' => ('À VALIDER', StockColors.warnTint, StockColors.warn),
      _ => ('BROUILLON', const Color(0xFFF0F2EF), StockColors.muted),
    };
    final sub = switch (n.status) {
      'validated' =>
        '${n.grantedCount} accordée(s) · ${n.refusedCount} refusée(s) · par ${n.validatedBy ?? '?'}'
            '${n.validatedAt == null ? '' : ' le ${fmt.format(n.validatedAt!)}'}',
      'sent' => 'envoyée par ${n.sentBy ?? '?'}${n.sentAt == null ? '' : ' le ${fmt.format(n.sentAt!)}'}',
      _ => 'par ${n.createdBy}${n.updatedAt == null ? '' : ' · modifiée le ${fmt.format(n.updatedAt!)}'}',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _open(n),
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
                      Text(
                        '${n.number} · ${n.linesCount} ligne${n.linesCount > 1 ? 's' : ''}'
                        '${n.autoCount > 0 ? ' (${n.autoCount} auto)' : ''}',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                      ),
                      const SizedBox(height: 2),
                      Text(sub, style: const TextStyle(fontSize: 12, color: StockColors.muted)),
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

/// Liste envoyée ou validée (maquette écran 22). La direction (stock.besoins.valider) accorde,
/// réduit ou refuse chaque ligne, avec un commentaire, puis valide la liste.
class StockNeedDetailScreen extends StatefulWidget {
  final String needId;
  final bool canValidate;
  final bool canDeliver; // créer la livraison d'une ligne accordée sans bâtiment

  const StockNeedDetailScreen({super.key, required this.needId, this.canValidate = false, this.canDeliver = false});

  @override
  State<StockNeedDetailScreen> createState() => _StockNeedDetailScreenState();
}

class _Decision {
  String? decision; // granted | reduced | refused
  final TextEditingController qty = TextEditingController();
  final TextEditingController note = TextEditingController();
}

class _StockNeedDetailScreenState extends State<StockNeedDetailScreen> {
  final _api = StockService.instance;
  final _comment = TextEditingController();
  final Map<String, _Decision> _dec = {};
  StockNeed? _n;
  bool _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _comment.dispose();
    for (final d in _dec.values) {
      d.qty.dispose();
      d.note.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final n = await _api.need(widget.needId);
      if (!mounted) return;
      setState(() {
        _n = n;
        for (final l in n.lines) {
          _dec.putIfAbsent(l.id, _Decision.new);
        }
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  bool get _editing => widget.canValidate && (_n?.sent ?? false);

  Future<void> _validate() async {
    final n = _n!;
    final out = <Map<String, dynamic>>[];
    final summary = <(StockNeedLine, String, double)>[]; // ligne, décision finale, quantité accordée
    for (var i = 0; i < n.lines.length; i++) {
      final l = n.lines[i];
      final d = _dec[l.id]!;
      if (d.decision == null) {
        stockSnack(context, 'Ligne ${i + 1} (${l.itemName}) : choisissez Accorder, Réduire ou Refuser');
        return;
      }
      double? q;
      var decision = d.decision!;
      if (decision == 'reduced') {
        q = double.tryParse(d.qty.text.trim().replaceAll(',', '.'));
        if (q == null || q <= 0) {
          stockSnack(context, 'Ligne ${i + 1} (${l.itemName}) : indiquez la quantité accordée');
          return;
        }
        if (q > l.quantity) {
          stockSnack(
            context,
            'Ligne ${i + 1} (${l.itemName}) : pas plus que la quantité demandée (${stockQty(l.quantity)} ${l.unit})',
          );
          return;
        }
        if (q == l.quantity) decision = 'granted'; // toute la quantité : accordée
      }
      summary.add((l, decision, decision == 'granted' ? l.quantity : (decision == 'reduced' ? q! : 0)));
      out.add({
        'lineId': l.id,
        'decision': d.decision,
        'quantity': q,
        'note': d.note.text.trim().isEmpty ? null : d.note.text.trim(),
      });
    }
    if (!await _confirmValidation(n, summary) || !mounted) return;
    try {
      final res = await runBlocking(
        context,
        () => _api.validateNeed(
          widget.needId,
          decisions: out,
          comment: _comment.text.trim().isEmpty ? null : _comment.text.trim(),
        ),
      );
      if (!mounted) return;
      _changed = true;
      setState(() => _n = res);
      final created = res.lines.where((l) => l.deliveryNumber != null).length;
      stockSnack(
        context,
        created == 0 ? 'Liste ${res.number} validée' : 'Liste ${res.number} validée · $created livraison(s) à expédier',
        ok: true,
      );
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  /// Récapitulatif avant validation : chaque article avec ce qui est accordé, réduit ou refusé.
  Future<bool> _confirmValidation(StockNeed n, List<(StockNeedLine, String, double)> summary) async {
    final granted = summary.where((s) => s.$2 == 'granted').length;
    final reduced = summary.where((s) => s.$2 == 'reduced').length;
    final refused = summary.where((s) => s.$2 == 'refused').length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Valider la liste ${n.number} ?'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Êtes-vous sûr de vouloir valider :', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                for (final (l, decision, qty) in summary)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          switch (decision) {
                            'granted' => '✓ ',
                            'reduced' => '− ',
                            _ => '✕ ',
                          },
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            color: switch (decision) {
                              'granted' => StockColors.ok,
                              'reduced' => StockColors.warn,
                              _ => const Color(0xFF9B1C1C),
                            },
                          ),
                        ),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${l.itemName}${l.farmName == null ? '' : ' (→ ${l.farmName})'} : ',
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                TextSpan(
                                  text: switch (decision) {
                                    'granted' => '${stockQty(qty)} ${l.unit} accordé(s)',
                                    'reduced' =>
                                      '${stockQty(qty)} ${l.unit} accordé(s) sur ${stockQty(l.quantity)} demandé(s)',
                                    _ => 'refusé (${stockQty(l.quantity)} ${l.unit} demandé(s))',
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const Divider(height: 20),
                if (summary.any((s) => s.$2 != 'refused' && s.$1.farmId == null))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '${summary.where((s) => s.$2 != 'refused' && s.$1.farmId == null).length} ligne(s) sans bâtiment : '
                      'pas de livraison (réapprovisionnement du magasin). Vous pourrez la créer ensuite.',
                      style: const TextStyle(fontSize: 12.5, color: StockColors.warn),
                    ),
                  ),
                if (summary.any((s) => s.$2 != 'refused' && s.$1.farmId != null))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '${summary.where((s) => s.$2 != 'refused' && s.$1.farmId != null).length} livraison(s) '
                      '« à expédier » seront créées vers les bâtiments : l\'expéditeur choisira le lot et le chauffeur.',
                      style: const TextStyle(fontSize: 12.5, color: Color(0xFF1E5A96)),
                    ),
                  ),
                Text(
                  '$granted accordée(s) · $reduced réduite(s) · $refused refusée(s)',
                  style: const TextStyle(fontSize: 12.5, color: StockColors.muted),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Une fois validée, la liste ne pourra plus être modifiée.',
                  style: TextStyle(fontSize: 12.5, color: StockColors.muted),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: StockColors.teal),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Oui, valider'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  /// Ligne accordée sans livraison : choisir le bâtiment, confirmer, créer la livraison à expédier.
  Future<void> _deliverLine(StockNeed n, StockNeedLine l) async {
    final List<Farm> farms;
    try {
      farms = PermissionService.instance.visibleFarms(
        (await runBlocking(context, () => MongoService().getFarms())).where((f) => f.id != null).toList(),
        (f) => f.id,
      )..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
      return;
    }
    if (!mounted) return;
    final farm = await showDialog<Farm>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Livrer ${stockQty(l.grantedQuantity ?? 0)} ${l.unit} de ${l.itemName} à…'),
        children: [
          for (final f in farms)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, f),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(f.name)),
            ),
        ],
      ),
    );
    if (farm == null || !mounted) return;
    final ok = await stockConfirm(
      context,
      title: 'Créer la livraison ?',
      lines: [
        'Êtes-vous sûr de vouloir créer la livraison de ${stockQty(l.grantedQuantity ?? 0)} ${l.unit} '
            'de ${l.itemName} vers ${farm.name} ?',
        'Elle part « À EXPÉDIER » : l\'expéditeur choisira le lot et le chauffeur.',
      ],
      confirm: 'Oui, créer',
    );
    if (!ok || !mounted) return;
    try {
      final res = await runBlocking(context, () => _api.deliverNeedLine(n.id, l.id, farmId: farm.id!));
      if (!mounted) return;
      _changed = true;
      setState(() => _n = res);
      final created = res.lines.where((x) => x.id == l.id).firstOrNull?.deliveryNumber;
      stockSnack(context, 'Livraison ${created ?? ''} à expédier vers ${farm.name}', ok: true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _n;
    final fmt = DateFormat("dd/MM/yyyy 'à' HH:mm");
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        backgroundColor: StockColors.surface,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          foregroundColor: StockColors.ink,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(n?.number ?? 'Besoins', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              if (n != null)
                Text(
                  n.validated
                      ? 'validée par ${n.validatedBy ?? '?'}'
                      : 'envoyée par ${n.sentBy ?? '?'}${n.sentAt == null ? '' : ' le ${fmt.format(n.sentAt!)}'}',
                  style: const TextStyle(fontSize: 12, color: StockColors.muted),
                ),
            ],
          ),
        ),
        body: _error != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                  ],
                ),
              )
            : n == null
            ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
                children: [
                  _counters(n),
                  const SizedBox(height: 12),
                  if (n.note != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text('« ${n.note} »', style: const TextStyle(color: StockColors.muted)),
                    ),
                  for (final l in n.lines) _lineCard(n, l),
                  if (_editing) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _comment,
                      maxLines: 3,
                      decoration: stockInput('Commentaire de la direction (facultatif)'),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: StockColors.teal,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _validate,
                      icon: const Icon(Icons.verified_outlined),
                      label: const Text('Valider la liste'),
                    ),
                  ] else if (n.validated && n.directionComment != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: StockColors.okTint, borderRadius: BorderRadius.circular(12)),
                      child: Text(
                        'Direction : « ${n.directionComment} »',
                        style: const TextStyle(color: StockColors.ok, height: 1.35),
                      ),
                    ),
                  ] else if (n.sent)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'En attente de la validation de la direction.',
                        style: TextStyle(color: StockColors.muted),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _counters(StockNeed n) {
    Widget box(String v, String label, Color c) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: StockColors.border),
        ),
        child: Column(
          children: [
            Text(
              v,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c),
            ),
            Text(label, style: const TextStyle(fontSize: 11.5, color: StockColors.muted)),
          ],
        ),
      ),
    );
    final decisions = [for (final l in n.lines) n.validated ? l.decision : _dec[l.id]?.decision];
    final granted = decisions.where((d) => d == 'granted' || d == 'reduced').length;
    final refused = decisions.where((d) => d == 'refused').length;
    return Row(
      children: [
        box('${n.lines.length}', 'Lignes', StockColors.tealDark),
        const SizedBox(width: 8),
        box('$granted', 'Accordées', StockColors.ok),
        const SizedBox(width: 8),
        box('$refused', 'Refusées', const Color(0xFF9B1C1C)),
      ],
    );
  }

  Widget _lineCard(StockNeed n, StockNeedLine l) {
    final d = _dec[l.id]!;
    final decision = n.validated ? l.decision : d.decision;
    final border = switch (decision) {
      'granted' => const Color(0xFFBFD8C5),
      'reduced' => const Color(0xFFF1D28F),
      'refused' => const Color(0xFFF0C4C4),
      _ => StockColors.border,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: decision == null ? 1 : 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StockPhoto(fileId: l.photoFileId, fallback: l.categoryIcon, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${l.itemName} · ${stockQty(l.quantity)} ${l.unit}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (l.auto) ...[
                          const SizedBox(width: 6),
                          const StockTag('AUTO', background: StockColors.tealTint, foreground: StockColors.tealDark),
                        ],
                      ],
                    ),
                    Text(
                      [
                        if (l.farmName != null) '→ ${l.farmName}',
                        l.locationId == null ? 'sans lieu' : '${l.inFridge ? '❄' : '🏬'} ${l.locationName}',
                        if (l.reason != null && l.reason!.isNotEmpty) l.reason!,
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12, color: StockColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (n.validated) ...[
            const SizedBox(height: 6),
            Text(
              switch (l.decision) {
                'granted' => '✓ Accordée',
                'reduced' => '− Réduite à ${stockQty(l.grantedQuantity ?? 0)} ${l.unit}',
                _ => '✕ Refusée',
              },
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: switch (l.decision) {
                  'granted' => StockColors.ok,
                  'reduced' => StockColors.warn,
                  _ => const Color(0xFF9B1C1C),
                },
              ),
            ),
            if (l.decisionNote != null)
              Text('« ${l.decisionNote} »', style: const TextStyle(fontSize: 12.5, color: StockColors.muted)),
            if (l.deliveryNumber != null)
              Text(
                '🚚 Livraison ${l.deliveryNumber} créée : à expédier vers ${l.farmName}',
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF1E5A96), fontWeight: FontWeight.w700),
              )
            else if (widget.canDeliver && l.decision != 'refused' && (l.grantedQuantity ?? 0) > 0) ...[
              const SizedBox(height: 6),
              const Text(
                'Sans bâtiment : aucune livraison créée (réapprovisionnement du magasin).',
                style: TextStyle(fontSize: 12, color: StockColors.muted),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF1E5A96)),
                  onPressed: () => _deliverLine(n, l),
                  icon: const Icon(Icons.local_shipping_outlined, size: 18),
                  label: const Text('Livrer à un bâtiment'),
                ),
              ),
            ],
          ] else if (_editing) ...[
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'granted', label: Text('✓ Accorder')),
                ButtonSegment(value: 'reduced', label: Text('− Réduire')),
                ButtonSegment(value: 'refused', label: Text('✕ Refuser')),
              ],
              emptySelectionAllowed: true,
              showSelectedIcon: false,
              selected: d.decision == null ? <String>{} : {d.decision!},
              onSelectionChanged: (v) => setState(() => d.decision = v.isEmpty ? null : v.first),
            ),
            if (d.decision == 'reduced') ...[
              const SizedBox(height: 8),
              TextField(
                controller: d.qty,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: stockInput(
                  'Quantité accordée (sur ${stockQty(l.quantity)} demandés)',
                  suffix: l.unit,
                ).copyWith(isDense: true),
              ),
            ],
            if (d.decision != null && d.decision != 'granted') ...[
              const SizedBox(height: 8),
              TextField(
                controller: d.note,
                decoration: stockInput(
                  'Commentaire (facultatif)',
                  hint: 'ex. 15 dispo à Tomdjo 2 : faire un transfert',
                ).copyWith(isDense: true),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
