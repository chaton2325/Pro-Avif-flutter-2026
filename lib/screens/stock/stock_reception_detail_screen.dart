import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_reception_form_screen.dart';

/// Détail d'une réception (maquette écran 18). La personne qui valide (stock.valider_reception)
/// saisit le coût unitaire en FCFA de chaque ligne, puis valide : chaque lot entre AUSSITÔT en
/// stock (quantité comptée) avec son coût. Elle peut aussi refuser avec un motif ; le magasinier
/// corrige une réception refusée et la renvoie. Les coûts ne sont montrés qu'à qui peut valider.
/// Renvoie (pop) true si quelque chose a changé.
class StockReceptionDetailScreen extends StatefulWidget {
  final String receptionId;
  final bool canValidate;
  final bool canReceive;

  const StockReceptionDetailScreen({
    super.key,
    required this.receptionId,
    this.canValidate = false,
    this.canReceive = false,
  });

  @override
  State<StockReceptionDetailScreen> createState() => _StockReceptionDetailScreenState();
}

class _StockReceptionDetailScreenState extends State<StockReceptionDetailScreen> {
  final _api = StockService.instance;
  final _comment = TextEditingController();
  final _fmt = DateFormat("dd/MM/yyyy 'à' HH:mm");
  StockReception? _r;
  String? _error;
  bool _changed = false;
  final Map<int, TextEditingController> _costs = {}; // coût unitaire FCFA, par n° de ligne

  TextEditingController _costCtl(int i) => _costs.putIfAbsent(i, TextEditingController.new);

  double? _cost(int i) {
    final t = _costCtl(i).text.trim().replaceAll(' ', '').replaceAll(',', '.');
    return t.isEmpty ? null : double.tryParse(t);
  }

  double get _total {
    final r = _r;
    if (r == null) return 0;
    var t = 0.0;
    for (var i = 0; i < r.lines.length; i++) {
      t += (_cost(i) ?? 0) * r.lines[i].quantity;
    }
    return t;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _comment.dispose();
    for (final c in _costs.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await _api.reception(widget.receptionId);
      if (mounted) {
        setState(() {
          _r = r;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _validate() async {
    final r = _r!;
    // Un coût unitaire (FCFA) pour chaque ligne, obligatoire.
    for (var i = 0; i < r.lines.length; i++) {
      final c = _cost(i);
      if (c == null || c < 0) {
        stockSnack(context, 'Ligne ${i + 1} (${r.lines[i].itemName}) : indiquez le coût unitaire en FCFA');
        return;
      }
    }
    final costs = [for (var i = 0; i < r.lines.length; i++) _cost(i)!];
    final ok = await stockConfirm(
      context,
      title: 'Valider la réception ?',
      lines: [
        'Êtes-vous sûr de vouloir valider ${r.number} ? Les produits entrent en stock tout de suite :',
        for (var i = 0; i < r.lines.length; i++)
          '• ${stockQty(r.lines[i].quantity)} ${r.lines[i].unit} de ${r.lines[i].itemName} × '
              '${stockFcfa(costs[i])} = ${stockFcfa(costs[i] * r.lines[i].quantity)}',
        'Coût total : ${stockFcfa(_total)}',
        if (r.gapsCount > 0)
          '${r.gapsCount} écart(s) avec le bon de livraison : ce sont les quantités comptées qui entrent.',
      ],
      confirm: 'Oui, valider',
    );
    if (!ok || !mounted) return;
    try {
      final comment = _comment.text.trim();
      final res = await runBlocking(
        context,
        () => _api.validateReception(r.id, comment.isEmpty ? null : comment, costs),
      );
      if (!mounted) return;
      _changed = true;
      setState(() => _r = res);
      stockSnack(context, 'Réception validée : les produits sont entrés en stock', ok: true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _refuse() async {
    final reason = await showStockTextDialog(
      context,
      title: 'Refuser la réception',
      message: "Rien n'entre en stock. La réception revient au magasinier avec votre motif.",
      label: 'Motif du refus',
      hint: 'ex. mauvais lot livré',
      initial: _comment.text.trim(),
      maxLines: 2,
      confirm: 'Refuser',
      confirmColor: const Color(0xFF9B1C1C),
    );
    if (reason == null || !mounted) return;
    if (reason.isEmpty) {
      stockSnack(context, 'Indiquez le motif du refus');
      return;
    }
    final ok = await stockConfirm(
      context,
      title: 'Refuser la réception ?',
      lines: [
        'Êtes-vous sûr de vouloir refuser ${_r!.number} ?',
        'Motif : $reason',
        "Rien n'entre en stock. Elle revient au magasinier pour correction.",
      ],
      confirm: 'Oui, refuser',
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      final res = await runBlocking(context, () => _api.refuseReception(_r!.id, reason));
      if (!mounted) return;
      _changed = true;
      setState(() => _r = res);
      stockSnack(context, 'Réception refusée et renvoyée au magasinier', ok: true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _correct() async {
    final saved = await Navigator.push<StockReception>(
      context,
      MaterialPageRoute(builder: (_) => StockReceptionFormScreen(reception: _r)),
    );
    if (saved == null || !mounted) return;
    _changed = true;
    setState(() => _r = saved);
    stockSnack(context, 'Réception renvoyée pour validation', ok: true);
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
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
              Text(
                r?.deliveryNote ?? r?.number ?? 'Réception',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
              ),
              if (r != null)
                Text(
                  'Reçue par ${r.createdBy}'
                  '${r.createdAt == null ? '' : ' le ${DateFormat('dd/MM').format(r.createdAt!)}'}',
                  style: const TextStyle(fontSize: 12, color: StockColors.muted),
                ),
            ],
          ),
        ),
        bottomNavigationBar: r == null ? null : _actions(r),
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
            : r == null
            ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
            : RefreshIndicator(
                color: StockColors.teal,
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  children: [
                    _statusBanner(r),
                    Row(
                      children: [
                        _kpi('${r.lines.length}', 'Lots'),
                        const SizedBox(width: 8),
                        _kpi(stockQty(r.unitsCount), 'Unités'),
                        const SizedBox(width: 8),
                        _kpi('${r.gapsCount}', 'À revoir', warn: r.gapsCount > 0),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (r.pending && widget.canValidate)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Indiquez le coût unitaire en FCFA de chaque produit, puis validez : '
                          'les produits entrent en stock aussitôt.',
                          style: TextStyle(fontSize: 13, color: StockColors.muted, height: 1.35),
                        ),
                      ),
                    for (var i = 0; i < r.lines.length; i++) _line(r, i),
                    if (widget.canValidate && (r.pending || r.totalCost != null)) _totalBox(r),
                    if (r.note != null) ...[
                      const SizedBox(height: 6),
                      Text('Remarque du magasinier : ${r.note}', style: const TextStyle(color: StockColors.muted)),
                    ],
                    if (r.pending && widget.canValidate) ...[
                      const SizedBox(height: 14),
                      TextField(
                        controller: _comment,
                        maxLines: 2,
                        decoration: stockInput('Commentaire du comptable (facultatif)'),
                      ),
                    ],
                    const SizedBox(height: 18),
                    const Text(
                      'HISTORIQUE',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: .6,
                        color: StockColors.muted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final h in r.history.reversed) _event(h),
                  ],
                ),
              ),
      ),
    );
  }

  Widget? _actions(StockReception r) {
    final buttons = <Widget>[];
    if (r.pending && widget.canValidate) {
      buttons.addAll([
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF9B1C1C),
              side: const BorderSide(color: Color(0xFF9B1C1C)),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: _refuse,
            child: const Text('Refuser'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: StockColors.ok,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: _validate,
            icon: const Icon(Icons.verified_rounded),
            label: const Text('Valider la réception'),
          ),
        ),
      ]);
    } else if (!r.validated && widget.canReceive) {
      buttons.add(
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: StockColors.teal,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: _correct,
            icon: const Icon(Icons.edit_rounded),
            label: Text(r.refused ? 'Corriger et renvoyer' : 'Modifier'),
          ),
        ),
      );
    }
    if (buttons.isEmpty) return null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(children: buttons),
      ),
    );
  }

  Widget _statusBanner(StockReception r) {
    final (bg, fg, text) = switch (r.status) {
      'validated' => (
        StockColors.okTint,
        StockColors.ok,
        'Validée par ${r.validatedBy ?? '?'}${r.validatedAt == null ? '' : ' le ${_fmt.format(r.validatedAt!)}'} : '
            'les lots sont en stock.${r.comment == null ? '' : '\n« ${r.comment} »'}',
      ),
      'refused' => (
        const Color(0xFFFBE9E9),
        const Color(0xFF9B1C1C),
        'Refusée par ${r.refusedBy ?? '?'}${r.refusedAt == null ? '' : ' le ${_fmt.format(r.refusedAt!)}'} : '
            '« ${r.refuseReason ?? ''} ». Rien n\'est entré en stock.',
      ),
      _ => (StockColors.warnTint, StockColors.warn, 'À valider ${r.number} : rien n\'est encore entré en stock.'),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Text(
        text,
        style: TextStyle(color: fg, fontWeight: FontWeight.w600, height: 1.35),
      ),
    );
  }

  Widget _kpi(String value, String label, {bool warn = false}) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: warn ? StockColors.warnTint : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: warn ? const Color(0xFFF1D28F) : StockColors.border),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: warn ? StockColors.warn : StockColors.ink,
            ),
          ),
          Text(label, style: const TextStyle(fontSize: 11.5, color: StockColors.muted)),
        ],
      ),
    ),
  );

  /// Coût total de la réception (saisie en cours, ou enregistré après validation).
  Widget _totalBox(StockReception r) {
    final total = r.pending ? _total : (r.totalCost ?? 0);
    return Container(
      margin: const EdgeInsets.only(top: 2, bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          const Expanded(
            child: Text('Coût total de la réception', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          Text(
            stockFcfa(total),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: StockColors.tealDark),
          ),
        ],
      ),
    );
  }

  Widget _line(StockReception r, int i) {
    final l = r.lines[i];
    final exp = l.expiryDate == null ? null : DateTime.tryParse(l.expiryDate!);
    final editCost = r.pending && widget.canValidate;
    final c = editCost ? _cost(i) : l.unitCost;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: l.hasGap ? const Color(0xFFF1D28F) : StockColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _lineRow(l, exp),
          if (editCost) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _costCtl(i),
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: stockInput(
                'Coût unitaire',
                hint: 'ex. 2500',
                suffix: 'FCFA / ${l.unit}',
                helper: c == null ? 'Obligatoire pour valider' : 'Total de la ligne : ${stockFcfa(c * l.quantity)}',
              ),
            ),
          ] else if (widget.canValidate && l.unitCost != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${stockFcfa(l.unitCost!)} / ${l.unit} · total ${stockFcfa(l.totalCost ?? l.unitCost! * l.quantity)}',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: StockColors.tealDark),
              ),
            ),
        ],
      ),
    );
  }

  Widget _lineRow(ReceptionLine l, DateTime? exp) {
    return Row(
      children: [
        StockPhoto(fileId: l.photoFileId, fallback: l.categoryIcon, size: 52),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.itemName, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(
                [
                  l.noLot ? 'sans n° de lot' : 'lot ${l.lotNumber}',
                  if (exp != null) 'exp. ${DateFormat('MM/yyyy').format(exp)}',
                  '${l.locationType == 'frigo' ? '❄ ' : ''}${l.locationName}',
                ].join(' · '),
                style: const TextStyle(fontSize: 12, color: StockColors.muted),
              ),
              if (l.hasGap)
                Text(
                  'BL : ${stockQty(l.quantityDelivered!)} · compté : ${stockQty(l.quantity)} ${l.unit}',
                  style: const TextStyle(fontSize: 12, color: StockColors.warn, fontWeight: FontWeight.w700),
                ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('${stockQty(l.quantity)} ${l.unit}', style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            l.hasGap
                ? const StockTag('ÉCART', background: StockColors.warnTint, foreground: StockColors.warn)
                : const StockTag('OK', background: StockColors.okTint, foreground: StockColors.ok),
          ],
        ),
      ],
    );
  }

  Widget _event(ReceptionEvent h) {
    final (icon, color, verb) = switch (h.action) {
      'created' => (Icons.move_to_inbox_rounded, StockColors.teal, 'Saisie'),
      'edited' => (Icons.edit_rounded, StockColors.teal, 'Modifiée'),
      'resent' => (Icons.send_rounded, StockColors.teal, 'Corrigée et renvoyée'),
      'refused' => (Icons.block_rounded, const Color(0xFF9B1C1C), 'Refusée'),
      'validated' => (Icons.verified_rounded, StockColors.ok, 'Validée'),
      _ => (Icons.circle_outlined, StockColors.muted, h.action),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$verb par ${h.by}${h.at == null ? '' : ' · ${_fmt.format(h.at!)}'}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                if (h.note != null && h.note!.isNotEmpty)
                  Text('« ${h.note} »', style: const TextStyle(fontSize: 12.5, color: StockColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
