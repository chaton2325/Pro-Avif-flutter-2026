import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_move_sheet.dart';

/// Fiche de stock d'un article (maquette écran 12) : photo, stock total, seuil, les lots lieu
/// par lieu (avec « Déplacer »), puis tous les mouvements du plus récent au plus ancien avec
/// le solde après chacun.
class StockItemSheetScreen extends StatefulWidget {
  final String itemId;
  final bool canMove;

  const StockItemSheetScreen({super.key, required this.itemId, this.canMove = false});

  @override
  State<StockItemSheetScreen> createState() => _StockItemSheetScreenState();
}

class _StockItemSheetScreenState extends State<StockItemSheetScreen> {
  static const _page = 30;
  final _api = StockService.instance;
  StockItem? _item;
  List<StockLotPlace> _lots = [];
  List<StockSiteItem> _sites = []; // matériel non consommable : où il est dans les bâtiments
  final List<StockMovement> _moves = [];
  int _movesTotal = 0;
  bool _loadingMore = false;
  bool _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([_api.itemSheet(widget.itemId), _api.itemMovements(widget.itemId, limit: _page)]);
      if (!mounted) return;
      final (item, lots) = r[0] as (StockItem, List<StockLotPlace>);
      final (total, moves) = r[1] as (int, List<StockMovement>);
      final sites = item.consumable ? <StockSiteItem>[] : await _api.itemSites(widget.itemId);
      if (!mounted) return;
      setState(() {
        _sites = sites;
        _item = item;
        _lots = lots;
        _moves
          ..clear()
          ..addAll(moves);
        _movesTotal = total;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _more() async {
    if (_loadingMore) return; // pas de double chargement
    setState(() => _loadingMore = true);
    try {
      final (total, moves) = await _api.itemMovements(widget.itemId, skip: _moves.length, limit: _page);
      if (mounted) {
        setState(() {
          _moves.addAll(moves);
          _movesTotal = total;
        });
      }
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _move(StockLotPlace l) async {
    final item = _item!;
    final done = await showStockMoveSheet(
      context,
      itemName: item.name,
      unit: item.unit,
      requiresFridge: item.requiresFridge,
      lotId: l.lotId,
      lotNumber: l.lotNumber,
      fromLocationId: l.locationId,
      fromLocationName: l.locationName,
      available: l.quantity,
      toCheck: l.toCheck,
    );
    if (!done || !mounted) return;
    _changed = true;
    stockSnack(context, 'Lot ${l.lotNumber} déplacé', ok: true);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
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
              const Text('Fiche de stock', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              if (item != null)
                Text(
                  '${item.name} · ${item.categoryName ?? ''}',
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
            : item == null
            ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
            : RefreshIndicator(
                color: StockColors.teal,
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
                  children: [
                    _header(item),
                    const SizedBox(height: 16),
                    _title('Lots par lieu'),
                    if (_lots.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text('Plus aucun lot en stock.', style: TextStyle(color: StockColors.muted)),
                      ),
                    for (final l in _lots) _lotRow(item, l),
                    if (!item.consumable) ...[
                      const SizedBox(height: 16),
                      _title('Dans les bâtiments'),
                      if (_sites.isEmpty)
                        const Text('Aucun dans les bâtiments.', style: TextStyle(color: StockColors.muted)),
                      for (final s in _sites)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: StockColors.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '🏠 ${s.farmName}${s.noLot ? '' : ' · lot ${s.lotNumber}'}',
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                              Text(
                                '${stockQty(s.quantity)} ${item.unit}',
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ],
                          ),
                        ),
                    ],
                    const SizedBox(height: 16),
                    _title('Mouvements ($_movesTotal)'),
                    _movesTable(item),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _title(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      t.toUpperCase(),
      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: .6, color: StockColors.muted),
    ),
  );

  Widget _header(StockItem item) {
    final places = <String, double>{};
    for (final l in _lots) {
      places['${l.inFridge ? '❄ ' : '🏬 '}${l.locationName}'] =
          (places['${l.inFridge ? '❄ ' : '🏬 '}${l.locationName}'] ?? 0) + l.quantity;
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: item.low ? const Color(0xFFF1D28F) : StockColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StockPhoto(fileId: item.photoFileId, fallback: item.categoryIcon ?? '📦', size: 72),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Stock actuel : ${stockQty(item.stock)} ${item.unit}',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (item.minThreshold > 0) 'Seuil d\'alerte : ${stockQty(item.minThreshold)}',
                        '${item.lotsCount} lot${item.lotsCount > 1 ? 's' : ''}',
                        if (item.dosesPerUnit != null) '${item.dosesPerUnit} doses / ${item.unit}',
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12.5, color: StockColors.muted),
                    ),
                    if (item.low)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: StockTag('BAS', background: StockColors.warnTint, foreground: StockColors.warn),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (places.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in places.entries)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(99)),
                    child: Text(
                      '${e.key} · ${stockQty(e.value)}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: StockColors.tealDark),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _lotRow(StockItem item, StockLotPlace l) {
    final exp = l.expiryDate == null ? null : DateTime.tryParse(l.expiryDate!);
    final days = exp?.difference(DateUtils.dateOnly(DateTime.now())).inDays;
    final expColor = days == null
        ? StockColors.muted
        : days < 0
        ? const Color(0xFF9B1C1C)
        : days <= 30
        ? StockColors.warn
        : StockColors.muted;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: l.toCheck ? StockColors.warnTint : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: l.toCheck ? const Color(0xFFF1D28F) : StockColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        l.lotNumber == 'SANS-LOT' ? 'Sans n° de lot' : 'Lot ${l.lotNumber}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (l.toCheck) ...[
                      const SizedBox(width: 6),
                      const StockTag('À VÉRIFIER', background: Colors.white, foreground: StockColors.warn),
                    ],
                  ],
                ),
                Text(
                  '${l.inFridge ? '❄' : '🏬'} ${l.locationName}'
                  '${exp == null ? '' : ' · ${days! < 0 ? 'périmé le' : 'périme le'} ${DateFormat('dd/MM/yyyy').format(exp)}'}',
                  style: TextStyle(fontSize: 12, color: expColor),
                ),
              ],
            ),
          ),
          Text('${stockQty(l.quantity)} ${item.unit}', style: const TextStyle(fontWeight: FontWeight.w800)),
          if (widget.canMove)
            IconButton(
              tooltip: 'Déplacer ce lot',
              icon: const Icon(Icons.swap_horiz_rounded, color: StockColors.teal),
              onPressed: () => _move(l),
            )
          else
            const SizedBox(width: 12),
        ],
      ),
    );
  }

  Widget _movesTable(StockItem item) {
    if (_moves.isEmpty) {
      return const Text('Aucun mouvement.', style: TextStyle(color: StockColors.muted));
    }
    return Column(
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StockColors.border),
          ),
          child: Column(
            children: [
              _moveRow(const ['Date', 'Mouvement', 'Qté', 'Solde'], header: true),
              for (final m in _moves) _move2(m),
            ],
          ),
        ),
        if (_moves.length < _movesTotal)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: OutlinedButton.icon(
              onPressed: _loadingMore ? null : _more,
              icon: _loadingMore
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: StockColors.teal),
                    )
                  : const Icon(Icons.expand_more_rounded),
              label: Text('Voir plus (${_movesTotal - _moves.length})'),
            ),
          ),
      ],
    );
  }

  Widget _move2(StockMovement m) {
    final lot = m.lotNumber == null || m.lotNumber == 'SANS-LOT' ? '' : ' ${m.lotNumber}';
    final (label, color) = switch (m.type) {
      'entree' => ('Entrée$lot', StockColors.ok),
      'sortie' => ('Livr. ${m.farmName ?? m.fromLocationName ?? ''}', StockColors.warn),
      'retour' => ('↩ Retour$lot', StockColors.ok),
      'deplacement' => ('⇄ ${m.fromLocationName ?? '?'} → ${m.toLocationName ?? '?'}', StockColors.tealDark),
      _ => ('Correction$lot', StockColors.muted),
    };
    final qty = m.type == 'deplacement'
        ? '0'
        : m.delta > 0
        ? '+${stockQty(m.delta)}'
        : '−${stockQty(-m.delta)}';
    return InkWell(
      onTap: () => _showMove(m, label),
      child: _moveRow([
        m.at == null ? '' : DateFormat('dd/MM').format(m.at!),
        label,
        qty,
        stockQty(m.balance),
      ], color: color),
    );
  }

  void _showMove(StockMovement m, String label) {
    final fmt = DateFormat("dd/MM/yyyy 'à' HH:mm");
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(
                [
                  if (m.at != null) 'Le ${fmt.format(m.at!)}',
                  'par ${m.by.isEmpty ? '?' : m.by}',
                  'quantité ${stockQty(m.quantity)} ${_item?.unit ?? ''}',
                  if (m.lotNumber != null && m.lotNumber != 'SANS-LOT') 'lot ${m.lotNumber}',
                  'solde après : ${stockQty(m.balance)}',
                ].join('\n'),
                style: const TextStyle(height: 1.5),
              ),
              if (m.note != null && m.note!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('« ${m.note} »', style: const TextStyle(color: StockColors.muted)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _moveRow(List<String> c, {bool header = false, Color? color}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: StockColors.border)),
    ),
    child: Row(
      children: [
        Expanded(flex: 2, child: _cell(c[0], header)),
        Expanded(flex: 5, child: _cell(c[1], header)),
        Expanded(
          flex: 2,
          child: _cell(c[2], header, align: TextAlign.right, color: color, bold: true),
        ),
        Expanded(flex: 2, child: _cell(c[3], header, align: TextAlign.right, bold: true)),
      ],
    ),
  );

  Widget _cell(String t, bool header, {TextAlign align = TextAlign.left, Color? color, bool bold = false}) => Text(
    t,
    textAlign: align,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: header ? 11.5 : 13,
      fontWeight: header || bold ? FontWeight.w800 : FontWeight.w500,
      color: header ? StockColors.muted : (color ?? StockColors.ink),
    ),
  );
}
