import 'package:flutter/material.dart';
import '../../models/farm.dart';
import '../../models/stock.dart';
import '../../services/mongo_service.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';

/// CRÉER UNE EXPÉDITION (stock.envoi_direct), sans liste des besoins : un bâtiment, des produits
/// et leurs quantités (pas plus que le disponible). Elle attend « À EXPÉDIER » ; l'expéditeur
/// (stock.expedier) la valide ensuite (lots + chauffeur → sortie du stock → en route).
/// Renvoie (pop) true si l'expédition a été créée.
class StockShipmentNewScreen extends StatefulWidget {
  const StockShipmentNewScreen({super.key});

  @override
  State<StockShipmentNewScreen> createState() => _StockShipmentNewScreenState();
}

class _Line {
  final StockItem item;
  final TextEditingController qty = TextEditingController(text: '1');

  _Line(this.item);

  double get value => double.tryParse(qty.text.trim().replaceAll(',', '.')) ?? 0;
}

class _StockShipmentNewScreenState extends State<StockShipmentNewScreen> {
  static const _red = Color(0xFF9B1C1C);
  final _api = StockService.instance;
  final _note = TextEditingController();
  List<Farm>? _farms;
  List<StockItem> _items = [];
  Map<String, StockAvailability> _avail = {};
  Farm? _farm;
  final List<_Line> _lines = [];
  String? _error;

  bool get _showQty => PermissionService.instance.canSeeStockQty;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    for (final l in _lines) {
      l.qty.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([MongoService().getFarms(), _api.items(), _api.needsAvailability()]);
      if (!mounted) return;
      setState(() {
        _farms = (r[0] as List<Farm>).where((f) => f.id != null).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _items = (r[1] as List<StockItem>).where((i) => i.isActive).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _avail = r[2] as Map<String, StockAvailability>;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  double _free(String itemId) => _avail[itemId]?.free ?? 0;

  /// Problème d'une ligne (null : bon).
  String? _problem(_Line l) {
    if (l.value <= 0) return 'Indiquez une quantité';
    if (l.value > _free(l.item.id) + 1e-9) {
      return _showQty
          ? 'Pas plus que le disponible (${stockQty(_free(l.item.id))} ${l.item.unit})'
          : 'Quantité non disponible au magasin';
    }
    return null;
  }

  Future<void> _addProduct() async {
    final taken = {for (final l in _lines) l.item.id};
    final choices = _items.where((i) => !taken.contains(i.id)).toList();
    final search = TextEditingController();
    final picked = await showModalBottomSheet<StockItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final q = search.text.trim().toLowerCase();
          final shown = choices.where((i) => q.isEmpty || i.name.toLowerCase().contains(q)).toList();
          return SizedBox(
            height: MediaQuery.of(ctx).size.height * .75,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Ajouter un produit', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                  const SizedBox(height: 10),
                  stockSearchField(search, 'Rechercher un produit', () => setSheet(() {})),
                  const SizedBox(height: 8),
                  Expanded(
                    child: shown.isEmpty
                        ? const Center(
                            child: Text('Aucun produit', style: TextStyle(color: StockColors.muted)),
                          )
                        : ListView(
                            children: [
                              for (final i in shown)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  enabled: _free(i.id) > 0,
                                  leading: StockPhoto(
                                    fileId: i.photoFileId,
                                    fallback: i.categoryIcon ?? '📦',
                                    size: 38,
                                  ),
                                  title: Text(i.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  subtitle: Text(
                                    _free(i.id) <= 0
                                        ? 'Rien de disponible au magasin'
                                        : (_showQty ? 'Disponible : ${stockQty(_free(i.id))} ${i.unit}' : i.unit),
                                    style: TextStyle(fontSize: 12, color: _free(i.id) <= 0 ? _red : StockColors.muted),
                                  ),
                                  onTap: () => Navigator.pop(ctx, i),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    search.dispose();
    if (picked != null && mounted) setState(() => _lines.add(_Line(picked)));
  }

  Future<void> _create() async {
    if (_farm == null) return stockSnack(context, 'Choisissez le bâtiment');
    if (_lines.isEmpty) return stockSnack(context, 'Ajoutez au moins un produit');
    final bad = _lines.where((l) => _problem(l) != null).firstOrNull;
    if (bad != null) return stockSnack(context, '${bad.item.name} : ${_problem(bad)}');
    final ok = await stockConfirm(
      context,
      title: 'Créer l\'expédition ?',
      lines: [
        'Êtes-vous sûr de vouloir créer cette expédition vers ${_farm!.name} :',
        for (final l in _lines) '• ${l.item.name} : ${stockQty(l.value)} ${l.item.unit}',
        'Elle attend « À EXPÉDIER » : l\'expéditeur la valide (lots et chauffeur), alors le matériel sort du stock.',
      ],
      confirm: 'Oui, créer',
    );
    if (!ok || !mounted) return;
    try {
      final number = await runBlocking(
        context,
        () => _api.createShipment(
          farmId: _farm!.id!,
          lines: [for (final l in _lines) (itemId: l.item.id, quantity: l.value)],
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        ),
      );
      if (!mounted) return;
      stockSnack(context, 'Expédition $number créée : à expédier vers ${_farm!.name}', ok: true);
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Widget _round(IconData icon, VoidCallback? onTap) => Material(
    color: onTap == null ? const Color(0xFFF0F2EF) : StockColors.tealTint,
    shape: const CircleBorder(),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(icon, size: 20, color: onTap == null ? StockColors.muted : StockColors.tealDark),
      ),
    ),
  );

  Widget _lineCard(_Line l) {
    final problem = _problem(l);
    final v = l.value;
    final free = _free(l.item.id);
    void set(double x) => setState(() => l.qty.text = stockQty(x < 0 ? 0 : (x > free ? free : x)));
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: problem != null ? _red : StockColors.border, width: problem != null ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StockPhoto(fileId: l.item.photoFileId, fallback: l.item.categoryIcon ?? '📦', size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.item.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    if (_showQty)
                      Text(
                        'Disponible : ${stockQty(free)} ${l.item.unit}',
                        style: const TextStyle(fontSize: 12, color: StockColors.muted),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Retirer',
                icon: const Icon(Icons.close_rounded, color: StockColors.muted),
                onPressed: () => setState(() {
                  _lines.remove(l);
                  l.qty.dispose();
                }),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _round(Icons.remove_rounded, v > 1 ? () => set(v - 1) : null),
              const SizedBox(width: 8),
              SizedBox(
                width: 90,
                child: TextField(
                  controller: l.qty,
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  decoration: stockInput('').copyWith(labelText: '', isDense: true),
                ),
              ),
              const SizedBox(width: 6),
              // L'unité à côté du champ, pas dedans : elle cacherait le chiffre saisi.
              Text(
                l.item.unit,
                style: const TextStyle(fontWeight: FontWeight.w700, color: StockColors.muted),
              ),
              const SizedBox(width: 8),
              _round(Icons.add_rounded, v + 1 <= free ? () => set(v + 1) : null),
            ],
          ),
          if (problem != null) ...[
            const SizedBox(height: 6),
            Text(
              problem,
              style: const TextStyle(fontSize: 12, color: _red, fontWeight: FontWeight.w700),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final farms = _farms;
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: StockColors.tealDark,
        foregroundColor: Colors.white,
        title: const Text('Créer une expédition', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      ),
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, style: const TextStyle(color: _red)),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                ],
              ),
            )
          : farms == null
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(12)),
                  child: const Text(
                    'Expédition sans liste des besoins. Une fois créée, elle attend « À expédier » : '
                    'l\'expéditeur la valide (lots et chauffeur) et le matériel sort alors du stock.',
                    style: TextStyle(
                      fontSize: 13,
                      color: StockColors.tealDark,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _farm?.id,
                  isExpanded: true,
                  decoration: stockInput('Bâtiment qui reçoit').copyWith(fillColor: Colors.white, filled: true),
                  items: [for (final f in farms) DropdownMenuItem(value: f.id, child: Text(f.name))],
                  onChanged: (id) => setState(() => _farm = farms.firstWhere((f) => f.id == id)),
                ),
                const SizedBox(height: 16),
                Text('Produits (${_lines.length})', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(height: 8),
                for (final l in _lines) _lineCard(l),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    foregroundColor: StockColors.tealDark,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _addProduct,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Ajouter un produit'),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _note,
                  maxLines: 2,
                  decoration: stockInput(
                    'Remarque (facultatif)',
                    hint: 'ex. urgent, pour la vaccination de jeudi…',
                  ).copyWith(fillColor: Colors.white, filled: true),
                ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: StockColors.teal,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: farms == null ? null : _create,
            icon: const Icon(Icons.local_shipping_outlined),
            label: Text(
              'Créer l\'expédition (${_lines.length} produit${_lines.length > 1 ? 's' : ''})',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
          ),
        ),
      ),
    );
  }
}
