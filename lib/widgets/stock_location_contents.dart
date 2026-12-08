import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/stock.dart';
import '../services/stock_service.dart';
import '../utils/stock_colors.dart';
import '../screens/stock/stock_move_sheet.dart';
import 'stock_widgets.dart';

/// Contenu d'un lieu de stockage (frigo ou magasin) : chaque article avec sa photo, son total
/// et ses lots (n°, quantité, péremption, « à vérifier »). Réutilisable partout où l'on ouvre
/// un lieu.
class StockLocationContents extends StatefulWidget {
  final String locationId;
  final String emptyText;

  /// Nom du lieu et droit de déplacer (stock.deplacer) : si [canMove], chaque lot propose
  /// « Déplacer » (bouton sur la ligne du lot, ou appui long).
  final String locationName;
  final bool canMove;

  const StockLocationContents({
    super.key,
    required this.locationId,
    this.emptyText = 'Ce lieu est vide.',
    this.locationName = '',
    this.canMove = false,
  });

  @override
  State<StockLocationContents> createState() => _StockLocationContentsState();
}

class _StockLocationContentsState extends State<StockLocationContents> with AutomaticKeepAliveClientMixin {
  List<StockContentItem>? _items;
  String? _error;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Lots à afficher pour un article selon la recherche : tous si le nom de l'article
  /// correspond, sinon seulement les lots dont le n° correspond (vide = article masqué).
  List<StockContentLot> _shownLots(StockContentItem i) {
    final q = stockFold(_search.text.trim());
    if (q.isEmpty || stockFold(i.itemName).contains(q)) return i.lots;
    return i.lots.where((l) => stockFold(l.lotNumber).contains(q)).toList();
  }

  @override
  bool get wantKeepAlive => true; // pas de rechargement à chaque changement d'onglet

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await StockService.instance.locationContents(widget.locationId);
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final items = _items;
    if (_error != null) {
      return Center(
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
      );
    }
    if (items == null) return const Center(child: CircularProgressIndicator(color: StockColors.teal));
    final lots = items.fold<int>(0, (n, i) => n + i.lots.length);
    return RefreshIndicator(
      color: StockColors.teal,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 60),
              child: Column(
                children: [
                  const Text('🧊', style: TextStyle(fontSize: 40)),
                  const SizedBox(height: 8),
                  Text(
                    widget.emptyText,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: StockColors.muted),
                  ),
                ],
              ),
            )
          else ...[
            stockSearchField(_search, 'Rechercher un produit ou un n° de lot', () => setState(() {})),
            const SizedBox(height: 10),
            Text(
              '${items.length} article${items.length > 1 ? 's' : ''} · $lots lot${lots > 1 ? 's' : ''}',
              style: const TextStyle(fontSize: 12.5, color: StockColors.muted, fontWeight: FontWeight.w600),
            ),
            if (widget.canMove)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(10)),
                child: const Row(
                  children: [
                    Icon(Icons.drive_file_move_outline, size: 20, color: StockColors.tealDark),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Pour ranger un lot ailleurs (un autre magasin ou un frigo), touchez « Déplacer » '
                        'sur sa ligne, puis choisissez où il va et combien.',
                        style: TextStyle(fontSize: 12.5, color: StockColors.tealDark, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            for (final i in items)
              if (_shownLots(i).isNotEmpty) _itemCard(i, _shownLots(i)),
            if (_search.text.trim().isNotEmpty && items.every((i) => _shownLots(i).isEmpty))
              Padding(
                padding: const EdgeInsets.only(top: 30),
                child: Text(
                  'Aucun produit ni lot ne correspond à « ${_search.text.trim()} ».',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: StockColors.muted),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _itemCard(StockContentItem i, List<StockContentLot> shown) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: i.toCheck > 0 ? const Color(0xFFF1D28F) : StockColors.border),
    ),
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              StockPhoto(fileId: i.photoFileId, fallback: i.categoryIcon, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(i.itemName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    Text(
                      [
                        '${i.lots.length} lot${i.lots.length > 1 ? 's' : ''}',
                        if (i.dosesPerUnit != null) '${i.unit} de ${i.dosesPerUnit} doses',
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12, color: StockColors.muted),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    stockQty(i.total),
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: StockColors.tealDark),
                  ),
                  Text(i.unit, style: const TextStyle(fontSize: 11.5, color: StockColors.muted)),
                ],
              ),
            ],
          ),
        ),
        for (final l in shown) _lotRow(l, i),
      ],
    ),
  );

  Future<void> _move(StockContentLot l, StockContentItem i) async {
    final done = await showStockMoveSheet(
      context,
      itemName: i.itemName,
      unit: i.unit,
      requiresFridge: i.requiresFridge,
      lotId: l.lotId,
      lotNumber: l.lotNumber,
      fromLocationId: widget.locationId,
      fromLocationName: widget.locationName,
      available: l.quantity,
      toCheck: l.toCheck,
    );
    if (!done || !mounted) return;
    stockSnack(context, 'Lot ${l.lotNumber} déplacé', ok: true);
    _load();
  }

  Widget _lotRow(StockContentLot l, StockContentItem i) {
    final unit = i.unit;
    final exp = l.expiry;
    final days = exp?.difference(DateUtils.dateOnly(DateTime.now())).inDays;
    final (expColor, expText) = exp == null
        ? (StockColors.muted, 'sans péremption')
        : days! < 0
        ? (const Color(0xFF9B1C1C), 'périmé le ${DateFormat('dd/MM/yyyy').format(exp)}')
        : days <= 30
        ? (StockColors.warn, 'périme le ${DateFormat('dd/MM/yyyy').format(exp)} ($days j)')
        : (StockColors.muted, 'périme le ${DateFormat('dd/MM/yyyy').format(exp)}');
    return InkWell(
      onLongPress: widget.canMove ? () => _move(l, i) : null,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        decoration: BoxDecoration(
          color: l.toCheck ? StockColors.warnTint : const Color(0xFFF7F9FA),
          border: const Border(top: BorderSide(color: StockColors.border)),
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
                          'Lot ${l.lotNumber}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                      if (l.toCheck) ...[
                        const SizedBox(width: 6),
                        const StockTag('À VÉRIFIER', background: Colors.white, foreground: StockColors.warn),
                      ],
                    ],
                  ),
                  Text(expText, style: TextStyle(fontSize: 11.5, color: expColor)),
                  if (l.toCheck && l.toCheckReason != null)
                    Text(l.toCheckReason!, style: const TextStyle(fontSize: 11, color: Color(0xFF6B4A06))),
                ],
              ),
            ),
            Text('${stockQty(l.quantity)} $unit', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
            if (widget.canMove) ...[
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: StockColors.tealDark,
                  side: const BorderSide(color: StockColors.teal),
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () => _move(l, i),
                icon: const Icon(Icons.drive_file_move_outline, size: 18),
                label: const Text('Déplacer', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }
}
