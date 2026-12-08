import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_delivery_form_screen.dart' show StockLotChooser;
import 'stock_settings_screen.dart' show showStockDriverSheet;

/// Détail d'une livraison. À PRÉVALIDER : la personne chargée de prévalider (stock.prevalider)
/// l'accepte telle quelle ou la refuse avec un motif. À EXPÉDIER (prévalidée) : l'expéditeur
/// (stock.expedier) choisit le lot et le chauffeur puis valide l'expédition — la quantité
/// prévalidée, jamais modifiée, sort du stock à ce moment-là seulement — ou l'annule avec un
/// motif. EN ROUTE : le bâtiment confirme l'arrivée (stock.recevoir) —
/// quantité reçue et état (maquette écran 24) ; un écart ou un état autre que « bon » demande
/// une remarque. Le magasinier (stock.livrer) peut faire un RETOUR : la quantité revient dans
/// son lot et son lieu d'origine (on ne supprime jamais une livraison).
class StockDeliveryDetailScreen extends StatefulWidget {
  final String deliveryId;
  final bool canReceive;
  final bool canReturn;
  final bool canShip;
  final bool canPrevalidate;

  const StockDeliveryDetailScreen({
    super.key,
    required this.deliveryId,
    this.canReceive = false,
    this.canReturn = false,
    this.canShip = false,
    this.canPrevalidate = false,
  });

  @override
  State<StockDeliveryDetailScreen> createState() => _StockDeliveryDetailScreenState();
}

class _StockDeliveryDetailScreenState extends State<StockDeliveryDetailScreen> {
  final _api = StockService.instance;
  final _qty = TextEditingController();
  final _note = TextEditingController();
  String _state = 'bon';
  StockDelivery? _d;
  bool _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await _api.delivery(widget.deliveryId);
      if (!mounted) return;
      setState(() {
        _d = d;
        _qty.text = stockQty(d.sent); // par défaut : tout est arrivé
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  double? get _received => double.tryParse(_qty.text.trim().replaceAll(',', '.'));

  String? get _receiveProblem {
    final d = _d!;
    final q = _received;
    if (q == null || q < 0) return 'Quantité invalide';
    if (q > d.sent) return 'Au plus ${stockQty(d.sent)} ${d.unit} (envoyé)';
    if ((q < d.sent || _state != 'bon') && _note.text.trim().isEmpty) {
      return 'Expliquez l\'écart ou l\'état dans la remarque';
    }
    return null;
  }

  Future<void> _receive() async {
    final problem = _receiveProblem;
    if (problem != null) {
      stockSnack(context, problem);
      return;
    }
    final cur = _d!;
    final ok = await stockConfirm(
      context,
      title: 'Confirmer la réception ?',
      lines: [
        'Êtes-vous sûr de confirmer la réception de ${stockQty(_received!)} ${cur.unit} de ${cur.itemName} '
            'à ${cur.farmName} (état : ${stockArrivalStates[_state] ?? _state}) ?',
        if (_received! < cur.sent) 'Écart de ${stockQty(cur.sent - _received!)} ${cur.unit} : il sera signalé.',
      ],
      confirm: 'Oui, confirmer',
    );
    if (!ok || !mounted) return;
    try {
      final d = await runBlocking(
        context,
        () => _api.receiveDelivery(
          widget.deliveryId,
          quantity: _received!,
          state: _state,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        ),
      );
      if (!mounted) return;
      _changed = true;
      setState(() => _d = d);
      stockSnack(context, d.gap > 0 ? 'Réception confirmée avec un écart signalé' : 'Réception confirmée', ok: true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _return() async {
    final d = _d!;
    final res = await showModalBottomSheet<(double, String)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _ReturnSheet(delivery: d),
    );
    if (res == null || !mounted) return;
    final ok = await stockConfirm(
      context,
      title: 'Remettre en stock ?',
      lines: [
        'Êtes-vous sûr de remettre ${stockQty(res.$1)} ${d.unit} de ${d.itemName} en stock '
            '(lot ${d.lotNumber}, ${d.fromLocationName}) ?',
        'Motif : ${res.$2}',
      ],
      confirm: 'Oui, remettre en stock',
    );
    if (!ok || !mounted) return;
    try {
      final updated = await runBlocking(
        context,
        () => _api.returnDelivery(widget.deliveryId, quantity: res.$1, reason: res.$2),
      );
      if (!mounted) return;
      _changed = true;
      setState(() {
        _d = updated;
        if (updated.inTransit) _qty.text = stockQty(updated.sent);
      });
      stockSnack(context, '${stockQty(res.$1)} ${d.unit} remis en stock (${d.fromLocationName})', ok: true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _ship() async {
    final d = _d!;
    final res = await showModalBottomSheet<_ShipChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _ShipSheet(delivery: d),
    );
    if (res == null || !mounted) return;
    final ok = await stockConfirm(
      context,
      title: 'Valider l\'expédition ${d.number} ?',
      lines: [
        'Êtes-vous sûr de vouloir valider l\'expédition de ${stockQty(d.requestedQuantity)} ${d.unit} '
            'de ${d.itemName} vers ${d.farmName} ?',
        'Lot ${res.lot.lotNumber == 'SANS-LOT' ? 'sans n°' : res.lot.lotNumber} · depuis ${res.lot.locationName}',
        res.driverName == null ? 'Remis en main propre (sans chauffeur)' : 'Chauffeur : ${res.driverName}',
        'La quantité sort du stock MAINTENANT et la livraison part « EN ROUTE ».',
      ],
      confirm: 'Oui, valider l\'expédition',
    );
    if (!ok || !mounted) return;
    try {
      final updated = await runBlocking(
        context,
        () => _api.shipDelivery(widget.deliveryId, lotId: res.lot.lotId, driverId: res.driverId),
      );
      if (!mounted) return;
      _changed = true;
      setState(() {
        _d = updated;
        _qty.text = stockQty(updated.sent);
      });
      stockSnack(context, 'Livraison ${updated.number} en route vers ${updated.farmName}', ok: true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _prevalidate() async {
    final d = _d!;
    final ok = await stockConfirm(
      context,
      title: 'Prévalider la demande ${d.number} ?',
      lines: [
        'Êtes-vous sûr de vouloir prévalider ${stockQty(d.requestedQuantity)} ${d.unit} de ${d.itemName} '
            'pour ${d.farmName} ?',
        'Demandé par ${d.createdBy}. La quantité est prévalidée telle quelle : elle ne pourra plus être modifiée.',
        'La demande passe « À EXPÉDIER ». Rien ne sort du stock avant la validation de l\'expédition.',
      ],
      confirm: 'Oui, prévalider',
    );
    if (!ok || !mounted) return;
    try {
      final updated = await runBlocking(context, () => _api.prevalidateDelivery(widget.deliveryId));
      if (!mounted) return;
      _changed = true;
      setState(() => _d = updated);
      stockSnack(context, 'Demande ${updated.number} prévalidée : à expédier', ok: true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _refuse() async {
    final d = _d!;
    final reason = await showStockTextDialog(
      context,
      title: 'Refuser la demande ${d.number}',
      label: 'Motif (obligatoire)',
      confirm: 'Continuer',
    );
    if (reason == null || reason.trim().isEmpty || !mounted) return;
    final ok = await stockConfirm(
      context,
      title: 'Refuser cette demande ?',
      lines: [
        'Êtes-vous sûr de vouloir refuser la demande de ${stockQty(d.requestedQuantity)} ${d.unit} '
            'de ${d.itemName} pour ${d.farmName} ?',
        'Motif : ${reason.trim()}',
        'Rien ne sort du stock. Le refus est définitif.',
      ],
      confirm: 'Oui, refuser',
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      final updated = await runBlocking(context, () => _api.refuseDelivery(widget.deliveryId, reason: reason.trim()));
      if (!mounted) return;
      _changed = true;
      setState(() => _d = updated);
      stockSnack(context, 'Demande ${updated.number} refusée', ok: true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _cancel() async {
    final d = _d!;
    final reason = await showStockTextDialog(
      context,
      title: 'Annuler la livraison ${d.number}',
      label: 'Motif (obligatoire)',
      confirm: 'Continuer',
    );
    if (reason == null || reason.trim().isEmpty || !mounted) return;
    final ok = await stockConfirm(
      context,
      title: 'Annuler cette livraison ?',
      lines: [
        'Êtes-vous sûr de vouloir annuler la livraison de ${stockQty(d.requestedQuantity)} ${d.unit} '
            'de ${d.itemName} vers ${d.farmName} ?',
        'Motif : ${reason.trim()}',
        'Rien n\'est sorti du stock. L\'annulation est définitive.',
      ],
      confirm: 'Oui, annuler la livraison',
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      final updated = await runBlocking(context, () => _api.cancelDelivery(widget.deliveryId, reason: reason.trim()));
      if (!mounted) return;
      _changed = true;
      setState(() => _d = updated);
      stockSnack(context, 'Livraison ${updated.number} annulée', ok: true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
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
              Text(d?.number ?? 'Livraison', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              if (d != null) Text('→ ${d.farmName}', style: const TextStyle(fontSize: 12, color: StockColors.muted)),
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
            : d == null
            ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
                children: [
                  _summary(d),
                  const SizedBox(height: 14),
                  if (d.toPrevalidate) _prevalidateBlock(d),
                  if (d.pending) _pendingBlock(d),
                  if (d.cancelled) _cancelledBlock(d),
                  if (d.inTransit && widget.canReceive)
                    _receiveForm(d)
                  else if (d.status == 'received')
                    _receivedBlock(d),
                  if (d.inTransit && !widget.canReceive)
                    const Text(
                      'En attente de la confirmation du bâtiment.',
                      style: TextStyle(color: StockColors.muted),
                    ),
                  if (d.returns.isNotEmpty) ...[const SizedBox(height: 14), _returnsBlock(d)],
                  if (widget.canReturn && d.shipped && d.returnedQuantity < d.quantity) ...[
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: StockColors.tealDark,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: _return,
                      icon: const Icon(Icons.undo_rounded),
                      label: const Text('Retour en stock (corriger une erreur)'),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _box({required Widget child, Color color = Colors.white, Color border = StockColors.border}) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: border),
    ),
    child: child,
  );

  Widget _summary(StockDelivery d) {
    final fmt = DateFormat("dd/MM/yyyy 'à' HH:mm");
    final exp = d.expiryDate == null ? null : DateTime.tryParse(d.expiryDate!);
    return _box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StockPhoto(fileId: d.photoFileId, fallback: d.categoryIcon, size: 56),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d.itemName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    Text(
                      !d.shipped
                          ? 'lot choisi à l\'expédition'
                          : [
                              d.lotNumber == 'SANS-LOT' ? 'sans n° de lot' : 'lot ${d.lotNumber}',
                              if (exp != null) 'exp. ${DateFormat('MM/yyyy').format(exp)}',
                            ].join(' · '),
                      style: const TextStyle(fontSize: 12.5, color: StockColors.muted),
                    ),
                  ],
                ),
              ),
              Text(
                '${stockQty(d.quantity)} ${d.unit}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: StockColors.tealDark),
              ),
            ],
          ),
          const Divider(height: 22),
          if (d.shipped) _line('Depuis', '${d.fromFridge ? '❄ ' : '🏬 '}${d.fromLocationName}'),
          _line('Vers', d.farmName),
          if (d.shipped) _line('Chauffeur', d.driverName ?? 'remis en main propre'),
          if (d.shipped && d.quantity != d.requestedQuantity)
            _line('Demandé', '${stockQty(d.requestedQuantity)} ${d.unit}'),
          _line('Demande', '${d.createdAt == null ? '' : fmt.format(d.createdAt!)} par ${d.createdBy}'),
          if (d.needNumber != null) _line('Besoins', 'liste ${d.needNumber}'),
          if (d.shippedAt != null && d.shipped)
            _line('Expédiée', '${fmt.format(d.shippedAt!)} par ${d.shippedBy ?? '?'}'),
          if (d.note != null) _line('Remarque', d.note!),
        ],
      ),
    );
  }

  Widget _line(String k, String v) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 84,
          child: Text(k, style: const TextStyle(color: StockColors.muted, fontSize: 13)),
        ),
        Expanded(
          child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        ),
      ],
    ),
  );

  Widget _receiveForm(StockDelivery d) => _box(
    color: StockColors.warnTint,
    border: const Color(0xFFF1D28F),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Confirmer l\'arrivée au bâtiment', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        const SizedBox(height: 12),
        TextField(
          controller: _qty,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: stockInput(
            'Quantité reçue',
            suffix: d.unit,
            helper: 'Envoyé : ${stockQty(d.sent)} ${d.unit}',
          ).copyWith(fillColor: Colors.white, filled: true),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _state,
          isExpanded: true,
          decoration: stockInput('État à l\'arrivée').copyWith(fillColor: Colors.white, filled: true),
          items: [for (final e in stockArrivalStates.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => _state = v ?? 'bon'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          maxLines: 2,
          onChanged: (_) => setState(() {}),
          decoration: stockInput(
            'Remarque',
            hint: 'ex. 1 flacon cassé, glacière ouverte…',
          ).copyWith(fillColor: Colors.white, filled: true),
        ),
        if ((_received ?? d.sent) < d.sent) ...[
          const SizedBox(height: 8),
          Text(
            'Écart de ${stockQty(d.sent - (_received ?? d.sent))} ${d.unit} : il sera signalé au magasinier et au '
            'comptable. Rien ne revient en stock tout seul.',
            style: const TextStyle(fontSize: 12, color: Color(0xFF9B1C1C), height: 1.35),
          ),
        ],
        const SizedBox(height: 14),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: StockColors.teal,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: _receive,
          icon: const Icon(Icons.check_circle_outline_rounded),
          label: const Text('Confirmer la réception'),
        ),
      ],
    ),
  );

  Widget _pendingBlock(StockDelivery d) => _box(
    color: const Color(0xFFEAF2FB),
    border: const Color(0xFFBCD3EE),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Prévalidée · à expédier',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Color(0xFF1E5A96)),
        ),
        const SizedBox(height: 4),
        Text(
          d.prevalidationSource == 'needs'
              ? 'Validée par la direction (liste des besoins ${d.needNumber ?? ''})'
                    '${d.prevalidatedBy == null ? '' : ' · ${d.prevalidatedBy}'}'
              : 'Prévalidée${d.prevalidatedBy == null ? '' : ' par ${d.prevalidatedBy}'}'
                    '${d.prevalidatedAt == null ? '' : ' le ${DateFormat("dd/MM/yyyy 'à' HH:mm").format(d.prevalidatedAt!)}'}',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.35),
        ),
        const SizedBox(height: 4),
        Text(
          widget.canShip
              ? 'Quantité à expédier : ${stockQty(d.requestedQuantity)} ${d.unit} (ne se modifie pas). Choisissez le '
                    'lot et le chauffeur puis validez l\'expédition : c\'est à ce moment que le stock diminue.'
              : 'En attente de l\'expéditeur (lot, chauffeur, validation). Rien n\'est encore sorti du stock.',
          style: const TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.35),
        ),
        if (widget.canShip) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: StockColors.teal,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _ship,
            icon: const Icon(Icons.local_shipping_outlined),
            label: const Text('Préparer et valider l\'expédition'),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: const Color(0xFF9B1C1C)),
            onPressed: _cancel,
            icon: const Icon(Icons.block_rounded, size: 18),
            label: const Text('Annuler la livraison'),
          ),
        ],
      ],
    ),
  );

  /// À prévalider : accepter telle quelle ou refuser (stock.prevalider).
  Widget _prevalidateBlock(StockDelivery d) => _box(
    color: const Color(0xFFF3ECFB),
    border: const Color(0xFFD9C6F0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'À prévalider',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Color(0xFF6A3FA0)),
        ),
        const SizedBox(height: 4),
        Text(
          'Demandé par ${d.createdBy}'
          '${d.createdAt == null ? '' : ' le ${DateFormat("dd/MM/yyyy 'à' HH:mm").format(d.createdAt!)}'}'
          '${d.note == null ? '' : '\n« ${d.note} »'}',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.35),
        ),
        const SizedBox(height: 4),
        Text(
          widget.canPrevalidate
              ? 'Prévalidez la quantité demandée telle quelle, ou refusez avec un motif. Rien ne sort du stock.'
              : 'En attente de prévalidation. Rien n\'est encore sorti du stock.',
          style: const TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.35),
        ),
        if (widget.canPrevalidate && d.available != null) ...[const SizedBox(height: 10), _availableBox(d)],
        if (widget.canPrevalidate) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF6A3FA0),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: (d.available ?? double.infinity) < d.requestedQuantity ? null : _prevalidate,
            icon: const Icon(Icons.verified_outlined),
            label: Text('Prévalider (${stockQty(d.requestedQuantity)} ${d.unit})'),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: const Color(0xFF9B1C1C)),
            onPressed: _refuse,
            icon: const Icon(Icons.block_rounded, size: 18),
            label: const Text('Refuser la demande'),
          ),
        ],
      ],
    ),
  );

  /// Disponible en stock pour prévalider : la demande a pu être faite à 0, mais on ne valide
  /// que ce qui est réellement disponible.
  Widget _availableBox(StockDelivery d) {
    final av = d.available!;
    final ok = av >= d.requestedQuantity;
    final color = ok ? StockColors.ok : const Color(0xFF9B1C1C);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: ok ? StockColors.okTint : const Color(0xFFFBE9E9),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(ok ? Icons.inventory_2_outlined : Icons.error_outline_rounded, size: 20, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              ok
                  ? 'Disponible en stock : ${stockQty(av)} ${d.unit} (il en faut ${stockQty(d.requestedQuantity)})'
                  : 'Stock insuffisant : ${stockQty(av < 0 ? 0 : av)} ${d.unit} disponible(s) pour '
                        '${stockQty(d.requestedQuantity)} demandé(s). Impossible de prévalider tant que le '
                        "stock n'est pas là : attendez une réception, ou refusez la demande.",
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cancelledBlock(StockDelivery d) {
    final fmt = DateFormat("dd/MM/yyyy 'à' HH:mm");
    return _box(
      color: const Color(0xFFF3F3F1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            d.refused ? 'Refusée à la prévalidation' : 'Annulée',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: d.refused ? const Color(0xFF9B1C1C) : StockColors.muted,
            ),
          ),
          const SizedBox(height: 8),
          _line('Par', '${d.cancelledBy ?? '?'}${d.cancelledAt == null ? '' : ' le ${fmt.format(d.cancelledAt!)}'}'),
          if (d.cancelReason != null) _line('Motif', d.cancelReason!),
        ],
      ),
    );
  }

  Widget _receivedBlock(StockDelivery d) {
    final fmt = DateFormat("dd/MM/yyyy 'à' HH:mm");
    final gap = d.gap > 0;
    return _box(
      color: gap ? const Color(0xFFFBE9E9) : StockColors.okTint,
      border: gap ? const Color(0xFFF0C4C4) : const Color(0xFFBFD8C5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            gap ? 'Reçue avec un écart de ${stockQty(d.gap)} ${d.unit}' : 'Reçue au bâtiment',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: gap ? const Color(0xFF9B1C1C) : StockColors.ok,
            ),
          ),
          const SizedBox(height: 8),
          _line('Reçu', '${stockQty(d.receivedQuantity ?? 0)} ${d.unit}'),
          _line('État', stockArrivalStates[d.receivedState] ?? d.receivedState ?? '?'),
          _line('Par', '${d.receivedBy ?? '?'}${d.receivedAt == null ? '' : ' le ${fmt.format(d.receivedAt!)}'}'),
          if (d.receivedNote != null) _line('Remarque', d.receivedNote!),
        ],
      ),
    );
  }

  Widget _returnsBlock(StockDelivery d) {
    final fmt = DateFormat('dd/MM HH:mm');
    return _box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Retours en stock (${stockQty(d.returnedQuantity)} ${d.unit})',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          for (final r in d.returns)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '+${stockQty(r.quantity)} ${d.unit} · ${r.at == null ? '' : fmt.format(r.at!)} · ${r.by}\n« ${r.reason} »',
                style: const TextStyle(fontSize: 12.5, height: 1.35),
              ),
            ),
        ],
      ),
    );
  }
}

/// Saisie d'un retour : quantité (au plus ce qui n'est pas déjà revenu) et motif obligatoire.
class _ReturnSheet extends StatefulWidget {
  final StockDelivery delivery;

  const _ReturnSheet({required this.delivery});

  @override
  State<_ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends State<_ReturnSheet> {
  final _qty = TextEditingController();
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _ok() {
    final d = widget.delivery;
    final max = d.quantity - d.returnedQuantity;
    final q = double.tryParse(_qty.text.trim().replaceAll(',', '.'));
    String? err;
    if (q == null || q <= 0) {
      err = 'Quantité invalide';
    } else if (q > max) {
      err = 'Au plus ${stockQty(max)} ${d.unit}';
    } else if (_reason.text.trim().isEmpty) {
      err = 'Le motif est obligatoire';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    Navigator.pop(context, (q!, _reason.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.delivery;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Retour en stock', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text(
              'Revient dans le lot ${d.lotNumber} · ${d.fromLocationName}',
              style: const TextStyle(color: StockColors.muted),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _qty,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: stockInput(
                'Quantité qui revient',
                suffix: d.unit,
                helper: 'Au plus ${stockQty(d.quantity - d.returnedQuantity)} ${d.unit}',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reason,
              maxLines: 2,
              decoration: stockInput('Motif', hint: 'ex. erreur de quantité, mauvais bâtiment…'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
            ],
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: StockColors.teal,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _ok,
              child: const Text('Remettre en stock'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ce que l'expéditeur a choisi (la quantité est celle prévalidée : elle ne se choisit pas).
class _ShipChoice {
  final StockLotPlace lot;
  final String? driverId;
  final String? driverName;

  const _ShipChoice(this.lot, this.driverId, this.driverName);
}

/// Expédition : lot (le plus tôt périmé qui a toute la quantité est proposé) et chauffeur. La
/// quantité prévalidée est affichée, jamais modifiable.
class _ShipSheet extends StatefulWidget {
  final StockDelivery delivery;

  const _ShipSheet({required this.delivery});

  @override
  State<_ShipSheet> createState() => _ShipSheetState();
}

class _ShipSheetState extends State<_ShipSheet> {
  final _api = StockService.instance;
  List<StockLotPlace>? _lots;
  List<StockDriver> _drivers = [];
  StockLotPlace? _lot;
  String? _driverId;
  bool _handDelivered = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([_api.itemSheet(widget.delivery.itemId), _api.drivers()]);
      if (!mounted) return;
      final (_, lots) = r[0] as (StockItem, List<StockLotPlace>);
      setState(() {
        _lots = lots;
        _drivers = r[1] as List<StockDriver>;
        final need = widget.delivery.requestedQuantity;
        bool usable(StockLotPlace l) => !l.toCheck && l.quantity >= need;
        _lot =
            lots.where((l) => usable(l) && l.lotId == widget.delivery.lotId).firstOrNull ??
            lots.where(usable).firstOrNull;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _newDriver() async {
    final created = await showStockDriverSheet(context);
    if (created == null || !mounted) return;
    setState(() {
      _drivers.add(created);
      _driverId = created.id;
      _handDelivered = false;
    });
  }

  String? get _problem {
    final d = widget.delivery;
    if (_lot == null) return 'Choisissez un lot qui a les ${stockQty(d.requestedQuantity)} ${d.unit}';
    if (_lot!.toCheck) return 'Ce lot est « à vérifier » : il ne peut pas sortir';
    if (_lot!.quantity < d.requestedQuantity) {
      return 'Ce lot n\'a que ${stockQty(_lot!.quantity)} ${d.unit} ici : il faut ${stockQty(d.requestedQuantity)} '
          '${d.unit} (quantité prévalidée)';
    }
    if (_driverId == null && !_handDelivered) return 'Choisissez le chauffeur (ou « remis en main propre »)';
    return null;
  }

  void _ok() {
    final p = _problem;
    if (p != null) {
      setState(() => _error = p);
      return;
    }
    final driver = _drivers.where((x) => x.id == _driverId).firstOrNull;
    Navigator.pop(context, _ShipChoice(_lot!, driver?.id, driver?.name));
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.delivery;
    final lots = _lots;
    return SizedBox(
      height: MediaQuery.of(context).size.height * .85,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Expédier ${d.number}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text('${d.itemName} → ${d.farmName}', style: const TextStyle(color: StockColors.muted)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  const Icon(Icons.lock_outline_rounded, size: 18, color: StockColors.tealDark),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Quantité prévalidée : ${stockQty(d.requestedQuantity)} ${d.unit} (ne se modifie pas)',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: StockColors.tealDark),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: lots == null
                  ? Center(
                      child: _error != null
                          ? Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C)))
                          : const CircularProgressIndicator(color: StockColors.teal),
                    )
                  : ListView(
                      children: [
                        const Text(
                          'LOT ET LIEU',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: .6,
                            color: StockColors.muted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        StockLotChooser(
                          lots: lots,
                          selectedLotId: _lot?.lotId,
                          unit: d.unit,
                          onSelect: (l) => setState(() {
                            _lot = l;
                            _error = null;
                          }),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String?>(
                          initialValue: _handDelivered ? '__hand__' : _driverId,
                          isExpanded: true,
                          decoration: stockInput('Chauffeur'),
                          items: [
                            for (final x in _drivers) DropdownMenuItem<String?>(value: x.id, child: Text(x.name)),
                            const DropdownMenuItem<String?>(value: '__hand__', child: Text('— Remis en main propre —')),
                          ],
                          onChanged: (v) => setState(() {
                            _handDelivered = v == '__hand__';
                            _driverId = _handDelivered ? null : v;
                            _error = null;
                          }),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            style: TextButton.styleFrom(foregroundColor: StockColors.teal),
                            onPressed: _newDriver,
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Nouveau chauffeur'),
                          ),
                        ),
                      ],
                    ),
            ),
            if (_error != null && lots != null) ...[
              Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
              const SizedBox(height: 8),
            ],
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: StockColors.teal,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: lots == null ? null : _ok,
              icon: const Icon(Icons.local_shipping_outlined),
              label: const Text('Continuer'),
            ),
          ],
        ),
      ),
    );
  }
}
