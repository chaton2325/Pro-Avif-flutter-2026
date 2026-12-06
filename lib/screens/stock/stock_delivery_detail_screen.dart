import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';

/// Détail d'une livraison. EN ROUTE : le bâtiment confirme l'arrivée (stock.recevoir) —
/// quantité reçue et état (maquette écran 24) ; un écart ou un état autre que « bon » demande
/// une remarque. Le magasinier (stock.livrer) peut faire un RETOUR : la quantité revient dans
/// son lot et son lieu d'origine (on ne supprime jamais une livraison).
class StockDeliveryDetailScreen extends StatefulWidget {
  final String deliveryId;
  final bool canReceive;
  final bool canReturn;

  const StockDeliveryDetailScreen({
    super.key,
    required this.deliveryId,
    this.canReceive = false,
    this.canReturn = false,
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
                  if (d.inTransit && widget.canReceive) _receiveForm(d) else if (!d.inTransit) _receivedBlock(d),
                  if (d.inTransit && !widget.canReceive)
                    const Text(
                      'En attente de la confirmation du bâtiment.',
                      style: TextStyle(color: StockColors.muted),
                    ),
                  if (d.returns.isNotEmpty) ...[const SizedBox(height: 14), _returnsBlock(d)],
                  if (widget.canReturn && d.returnedQuantity < d.quantity) ...[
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
                      [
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
          _line('Depuis', '${d.fromFridge ? '❄ ' : '🏬 '}${d.fromLocationName}'),
          _line('Vers', d.farmName),
          _line('Chauffeur', d.driverName ?? 'remis en main propre'),
          _line('Sortie', '${d.createdAt == null ? '' : fmt.format(d.createdAt!)} par ${d.createdBy}'),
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
