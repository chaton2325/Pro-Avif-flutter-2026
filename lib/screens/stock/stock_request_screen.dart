import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_deliveries_screen.dart' show stockDeliveryCard, stockDeliveryStatus;

/// Carte d'une demande de matériel (DM-…) qui contient plusieurs matériels : bâtiment, auteur,
/// date, et chaque matériel avec sa quantité (et son état s'ils n'en sont pas tous au même point).
Widget stockRequestCard(List<StockDelivery> items, {required VoidCallback onTap, String? action}) {
  const violet = Color(0xFF6A3FA0);
  final first = items.first;
  final states = {for (final d in items) stockDeliveryStatus(d).$1};
  final mixed = states.length > 1;
  final (tag, bg, fg) = mixed ? ('EN COURS', const Color(0xFFF3F3F1), StockColors.ink) : stockDeliveryStatus(first);
  final farms = {for (final d in items) d.farmName}.toList()..sort();
  final shown = items.take(5).toList();
  final when = first.createdAt == null ? null : DateFormat('dd/MM HH:mm').format(first.createdAt!.toLocal());
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFD9C9EE), width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.receipt_long_rounded, color: violet, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Demande ${first.requestNumber ?? ''}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextSpan(
                            text: '  ·  ${items.length} matériel${items.length > 1 ? 's' : ''}',
                            style: const TextStyle(color: StockColors.muted, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                      style: const TextStyle(fontSize: 15),
                    ),
                  ),
                  StockTag(tag, background: bg, foreground: fg),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 8),
                child: Text(
                  [
                    '🏠 ${farms.join(', ')}',
                    if (first.createdBy.isNotEmpty) 'par ${first.createdBy}',
                    if (when != null) when,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: StockColors.muted),
                ),
              ),
              for (final d in shown)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      StockPhoto(fileId: d.photoFileId, fallback: d.categoryIcon, size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          d.itemName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (mixed) ...[
                        Builder(
                          builder: (_) {
                            final (t, b, f) = stockDeliveryStatus(d);
                            return StockTag(t, background: b, foreground: f);
                          },
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        '${stockQty(d.shipped ? d.quantity : d.requestedQuantity)} ${d.unit}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: violet),
                      ),
                    ],
                  ),
                ),
              if (items.length > shown.length)
                Padding(
                  padding: const EdgeInsets.only(left: 40, bottom: 4),
                  child: Text(
                    '+ ${items.length - shown.length} autre(s) matériel(s)',
                    style: const TextStyle(fontSize: 12.5, color: violet, fontWeight: FontWeight.w700),
                  ),
                ),
              const Divider(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  action ?? 'Voir la demande ›',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: violet),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Une demande de matériel (DM-…) et tous ses matériels, quel que soit leur état. Chaque
/// matériel s'ouvre pour être prévalidé / refusé, expédié ou réceptionné (selon les droits).
/// Renvoie (pop) true si quelque chose a changé.
class StockRequestScreen extends StatefulWidget {
  final String requestId;
  final String? requestNumber;
  final bool canPrevalidate;
  final bool canShip;
  final bool canReceive;

  /// Ouvre le détail d'un matériel ; renvoie true s'il a changé.
  final Future<bool?> Function(StockDelivery d) open;

  const StockRequestScreen({
    super.key,
    required this.requestId,
    this.requestNumber,
    required this.open,
    this.canPrevalidate = false,
    this.canShip = false,
    this.canReceive = false,
  });

  @override
  State<StockRequestScreen> createState() => _StockRequestScreenState();
}

class _StockRequestScreenState extends State<StockRequestScreen> {
  static const _red = Color(0xFF9B1C1C);
  List<StockDelivery>? _items;
  String? _error;
  bool _changed = false;
  Map<String, StockAvailability> _avail = {};
  final Map<String, TextEditingController> _qty = {}; // par livraison à valider
  final _comment = TextEditingController();

  @override
  void dispose() {
    for (final c in _qty.values) {
      c.dispose();
    }
    _comment.dispose();
    super.dispose();
  }

  List<StockDelivery> get _todo => (_items ?? const <StockDelivery>[]).where((d) => d.toPrevalidate).toList();

  bool get _deciding => widget.canPrevalidate && _todo.isNotEmpty;

  double _val(StockDelivery d) => double.tryParse((_qty[d.id]?.text ?? '').trim().replaceAll(',', '.')) ?? 0;

  double _free(StockDelivery d) => _avail[d.itemId]?.free ?? 0;

  bool _short(StockDelivery d) => _val(d) > 0 && _val(d) > _free(d) + 1e-9;

  void _setQty(StockDelivery d, double v) => setState(() {
    final max = d.requestedQuantity;
    _qty[d.id]!.text = stockQty(v < 0 ? 0 : (v > max ? max : v));
  });

  /// Valider toute la demande : récapitulatif, confirmation, puis un seul envoi.
  Future<void> _decide() async {
    final todo = _todo;
    final shortOnes = todo.where(_short).toList();
    if (shortOnes.isNotEmpty) {
      stockSnack(
        context,
        'Stock insuffisant : ${shortOnes.map((d) => '${d.itemName} (${stockQty(_free(d))} dispo)').join(', ')}. '
        'Réduisez ou refusez.',
      );
      return;
    }
    final refused = todo.where((d) => _val(d) <= 0).toList();
    if (refused.isNotEmpty && _comment.text.trim().isEmpty) {
      stockSnack(context, 'Indiquez le motif du refus dans le commentaire');
      return;
    }
    final ok = await stockConfirm(
      context,
      title: 'Valider la demande ${todo.first.requestNumber ?? ''} ?',
      lines: [
        'Êtes-vous sûr de vouloir valider cette demande pour ${todo.first.farmName} ?',
        for (final d in todo)
          _val(d) <= 0
              ? '✗ ${d.itemName} : refusé'
              : _val(d) < d.requestedQuantity
              ? '• ${d.itemName} : ${stockQty(_val(d))} ${d.unit} accordé(s) sur ${stockQty(d.requestedQuantity)}'
              : '✓ ${d.itemName} : ${stockQty(_val(d))} ${d.unit}',
        if (_comment.text.trim().isNotEmpty) 'Commentaire : ${_comment.text.trim()}',
        'Ce qui est accordé passe « À EXPÉDIER ». Rien ne sort du stock avant l\'expédition.',
      ],
      confirm: 'Oui, valider',
    );
    if (!ok || !mounted) return;
    try {
      await runBlocking(
        context,
        () => StockService.instance.decideRequest(widget.requestId, [
          for (final d in todo) (deliveryId: d.id, quantity: _val(d)),
        ], comment: _comment.text.trim().isEmpty ? null : _comment.text.trim()),
      );
      if (!mounted) return;
      _changed = true;
      stockSnack(context, 'Demande validée', ok: true);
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
      final (_, _, items) = await StockService.instance.deliveries(requestId: widget.requestId, limit: 100);
      final todo = items.where((d) => d.toPrevalidate).toList();
      final avail = widget.canPrevalidate && todo.isNotEmpty
          ? await StockService.instance.needsAvailability()
          : <String, StockAvailability>{};
      if (!mounted) return;
      setState(() {
        _items = items;
        _avail = avail;
        _error = null;
        for (final d in todo) {
          final free = avail[d.itemId]?.free ?? 0;
          final start = d.requestedQuantity < free ? d.requestedQuantity : (free < 0 ? 0.0 : free);
          _qty.putIfAbsent(d.id, () => TextEditingController(text: stockQty(start)));
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _open(StockDelivery d) async {
    if (await widget.open(d) == true && mounted) {
      _changed = true;
      _load();
    }
  }

  String? get _hint {
    final items = _items ?? const <StockDelivery>[];
    if (_deciding) {
      return 'Pour chaque matériel : « Tout », une quantité plus petite, ou « Refuser ». La quantité '
          'proposée est au plus ce qui est disponible. Puis validez toute la demande en bas.';
    }
    if (widget.canShip && items.any((d) => d.pending)) {
      return 'Touchez chaque matériel prévalidé pour choisir le lot et le chauffeur.';
    }
    if (widget.canReceive && items.any((d) => d.inTransit)) {
      return 'Touchez chaque matériel arrivé pour confirmer la quantité reçue.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final first = (items == null || items.isEmpty) ? null : items.first;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        backgroundColor: StockColors.surface,
        appBar: AppBar(
          backgroundColor: StockColors.tealDark,
          foregroundColor: Colors.white,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Demande ${first?.requestNumber ?? widget.requestNumber ?? ''}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              Text(
                items == null ? '' : '${items.length} matériel${items.length > 1 ? 's' : ''}',
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ],
          ),
        ),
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
            : items == null
            ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
            : RefreshIndicator(
                color: StockColors.teal,
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
                  children: [
                    if (first != null) _header(first, items),
                    if (_hint != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _hint!,
                          style: const TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.35),
                        ),
                      ),
                    const SizedBox(height: 14),
                    Text(
                      'MATÉRIELS (${items.length})',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: .6,
                        color: StockColors.muted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_deciding) ...[
                      for (final d in _todo) _decisionRow(d),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _comment,
                        maxLines: 2,
                        decoration: stockInput(
                          'Commentaire (obligatoire s\'il y a un refus)',
                          hint: 'ex. stock insuffisant, à redemander le mois prochain',
                        ),
                      ),
                      if (items.any((d) => !d.toPrevalidate)) ...[
                        const SizedBox(height: 16),
                        const Text(
                          'DÉJÀ TRAITÉS',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: .6,
                            color: StockColors.muted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final d in items.where((d) => !d.toPrevalidate))
                          stockDeliveryCard(d, onTap: () => _open(d)),
                      ],
                    ] else
                      for (final d in items) stockDeliveryCard(d, onTap: () => _open(d)),
                  ],
                ),
              ),
        bottomNavigationBar: !_deciding
            ? null
            : SafeArea(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(top: BorderSide(color: StockColors.border)),
                  ),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF6A3FA0),
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _decide,
                    icon: const Icon(Icons.verified_outlined),
                    label: Text(
                      'Valider la demande (${_todo.length} matériel${_todo.length > 1 ? 's' : ''})',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _round(IconData icon, VoidCallback? onTap) => Material(
    color: onTap == null ? const Color(0xFFF0F2EF) : const Color(0xFFF3ECFB),
    shape: const CircleBorder(),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(icon, size: 20, color: onTap == null ? StockColors.muted : const Color(0xFF6A3FA0)),
      ),
    ),
  );

  /// Un matériel à valider : demandé, disponible, quantité accordée (−/+), Tout / Refuser.
  Widget _decisionRow(StockDelivery d) {
    final v = _val(d);
    final short = _short(d);
    final a = _avail[d.itemId];
    final (tag, bg, fg) = short
        ? ('STOCK INSUFFISANT', const Color(0xFFFBE9E9), _red)
        : v <= 0
        ? ('REFUSÉ', const Color(0xFFFBE9E9), _red)
        : v < d.requestedQuantity
        ? ('RÉDUIT', StockColors.warnTint, StockColors.warn)
        : ('ACCORDÉ', StockColors.okTint, StockColors.ok);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: short ? _red : StockColors.border, width: short ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StockPhoto(fileId: d.photoFileId, fallback: d.categoryIcon, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d.itemName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    Text(
                      'Demandé : ${stockQty(d.requestedQuantity)} ${d.unit}',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              StockTag(tag, background: bg, foreground: fg),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            a == null ? 'Disponible : 0 ${d.unit}' : a.detail(d.unit),
            style: TextStyle(fontSize: 12, color: short ? _red : StockColors.muted, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _round(Icons.remove_rounded, v > 0 ? () => _setQty(d, v - 1) : null),
              SizedBox(
                width: 90,
                child: TextField(
                  controller: _qty[d.id],
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  decoration: stockInput('').copyWith(labelText: '', isDense: true),
                ),
              ),
              // L'unité à côté du champ, pas dedans : elle cachait le chiffre saisi.
              Text(
                d.unit,
                style: const TextStyle(fontWeight: FontWeight.w700, color: StockColors.muted),
              ),
              _round(Icons.add_rounded, v < d.requestedQuantity ? () => _setQty(d, v + 1) : null),
              ChoiceChip(
                label: const Text('Tout'),
                selected: v == d.requestedQuantity,
                showCheckmark: false,
                onSelected: (_) => _setQty(d, d.requestedQuantity),
              ),
              ChoiceChip(
                label: const Text('Refuser'),
                selected: v <= 0,
                showCheckmark: false,
                selectedColor: const Color(0xFFFBE9E9),
                onSelected: (_) => _setQty(d, 0),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _header(StockDelivery first, List<StockDelivery> items) {
    final counts = <String, (int, Color, Color)>{};
    for (final d in items) {
      final (t, b, f) = stockDeliveryStatus(d);
      final c = counts[t];
      counts[t] = ((c?.$1 ?? 0) + 1, b, f);
    }
    final farms = {for (final d in items) d.farmName}.toList()..sort();
    final when = first.createdAt == null
        ? null
        : DateFormat('EEEE d MMMM yyyy à HH:mm', 'fr_FR').format(first.createdAt!.toLocal());
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: StockColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('🏠 ${farms.join(', ')}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            [if (first.createdBy.isNotEmpty) 'Demandée par ${first.createdBy}', if (when != null) when].join(' · '),
            style: const TextStyle(fontSize: 12.5, color: StockColors.muted),
          ),
          if (first.note != null && first.note!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('« ${first.note} »', style: const TextStyle(fontStyle: FontStyle.italic)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final e in counts.entries)
                StockTag('${e.value.$1} ${e.key}', background: e.value.$2, foreground: e.value.$3),
            ],
          ),
        ],
      ),
    );
  }
}
