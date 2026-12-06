import 'dart:io';

import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../models/stock.dart';

/// Export de la fiche de stock d'un article sur une période (PDF ou Excel), partagé via la
/// feuille de partage du téléphone.
class StockExportService {
  static String _qty(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  static String movementLabel(StockMovement m) {
    final lot = m.lotNumber == null || m.lotNumber == 'SANS-LOT' ? '' : ' ${m.lotNumber}';
    return switch (m.type) {
      'entree' => 'Entrée$lot',
      'sortie' => 'Livraison ${m.farmName ?? ''}$lot',
      'deplacement' => 'Déplacement ${m.fromLocationName ?? '?'} → ${m.toLocationName ?? '?'}$lot',
      'retour' => 'Retour$lot',
      _ => 'Correction$lot',
    };
  }

  static String _period(DateTime? from, DateTime? to) {
    final f = DateFormat('dd/MM/yyyy');
    if (from == null && to == null) return 'Toute la période';
    if (from == null) return "Jusqu'au ${f.format(to!)}";
    if (to == null) return 'Depuis le ${f.format(from)}';
    return 'Du ${f.format(from)} au ${f.format(to)}';
  }

  static String _fileName(StockItem item, String ext) {
    final safe = item.name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
    return 'Fiche_stock_${safe}_${DateFormat('yyyyMMdd').format(DateTime.now())}.$ext';
  }

  /// Mouvements du plus ancien au plus récent pour la lecture « fiche de stock ».
  static Future<void> exportPdf({
    required StockItem item,
    required List<StockMovement> movements,
    required double? opening,
    required double closing,
    DateTime? from,
    DateTime? to,
  }) async {
    final rows = movements.reversed.toList();
    final dt = DateFormat('dd/MM/yyyy HH:mm');
    final doc = pw.Document();
    final teal = PdfColor.fromInt(0xFF0E6E7E);
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => [
          pw.Text(
            'Fiche de stock',
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: teal),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            '${item.name} · ${item.categoryName ?? ''} · unité : ${item.unit}',
            style: const pw.TextStyle(fontSize: 12),
          ),
          pw.Text(_period(from, to), style: const pw.TextStyle(fontSize: 11, color: PdfColors.grey700)),
          pw.SizedBox(height: 10),
          pw.Row(
            children: [
              if (opening != null) pw.Text('Stock au début : ${_qty(opening)}   '),
              pw.Text('Stock à la fin : ${_qty(closing)}   '),
              if (item.minThreshold > 0) pw.Text("Seuil d'alerte : ${_qty(item.minThreshold)}"),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'Mouvement', 'Lieu / bâtiment', 'Qté', 'Solde', 'Par'],
            data: [
              for (final m in rows)
                [
                  m.at == null ? '' : dt.format(m.at!.toLocal()),
                  movementLabel(m),
                  m.type == 'sortie' ? (m.fromLocationName ?? '') : (m.toLocationName ?? m.fromLocationName ?? ''),
                  m.type == 'deplacement' ? '0' : '${m.delta > 0 ? '+' : '−'}${_qty(m.delta.abs())}',
                  _qty(m.balance),
                  m.by,
                ],
            ],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9.5),
            headerDecoration: pw.BoxDecoration(color: teal),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignments: {3: pw.Alignment.centerRight, 4: pw.Alignment.centerRight},
            columnWidths: {
              0: const pw.FixedColumnWidth(78),
              1: const pw.FlexColumnWidth(3),
              2: const pw.FlexColumnWidth(2),
              3: const pw.FixedColumnWidth(40),
              4: const pw.FixedColumnWidth(44),
              5: const pw.FlexColumnWidth(1.4),
            },
          ),
          if (rows.isEmpty)
            pw.Padding(padding: const pw.EdgeInsets.only(top: 12), child: pw.Text('Aucun mouvement sur la période.')),
          pw.SizedBox(height: 14),
          pw.Text(
            'Édité le ${dt.format(DateTime.now())}',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
          ),
        ],
      ),
    );
    await Printing.sharePdf(bytes: await doc.save(), filename: _fileName(item, 'pdf'));
  }

  static Future<void> exportExcel({
    required StockItem item,
    required List<StockMovement> movements,
    required double? opening,
    required double closing,
    DateTime? from,
    DateTime? to,
  }) async {
    final rows = movements.reversed.toList();
    final dt = DateFormat('dd/MM/yyyy HH:mm');
    final excel = Excel.createExcel();
    final sheetName = excel.getDefaultSheet() ?? 'Sheet1';
    final sheet = excel[sheetName];
    TextCellValue t(String s) => TextCellValue(s);
    sheet.appendRow([t('Fiche de stock'), t(item.name)]);
    sheet.appendRow([t('Catégorie'), t(item.categoryName ?? '')]);
    sheet.appendRow([t('Unité'), t(item.unit)]);
    sheet.appendRow([t('Période'), t(_period(from, to))]);
    if (opening != null) sheet.appendRow([t('Stock au début'), DoubleCellValue(opening)]);
    sheet.appendRow([t('Stock à la fin'), DoubleCellValue(closing)]);
    sheet.appendRow([]);
    sheet.appendRow([
      t('Date'),
      t('Mouvement'),
      t('N° de lot'),
      t('Depuis'),
      t('Vers'),
      t('Bâtiment'),
      t('Quantité'),
      t('Solde'),
      t('Par'),
      t('Remarque'),
    ]);
    for (final m in rows) {
      sheet.appendRow([
        t(m.at == null ? '' : dt.format(m.at!.toLocal())),
        t(movementLabel(m)),
        t(m.lotNumber ?? ''),
        t(m.fromLocationName ?? ''),
        t(m.toLocationName ?? ''),
        t(m.farmName ?? ''),
        DoubleCellValue(m.type == 'deplacement' ? 0 : m.delta),
        DoubleCellValue(m.balance),
        t(m.by),
        t(m.note ?? ''),
      ]);
    }
    final bytes = excel.encode();
    if (bytes == null) throw Exception("Impossible de créer le fichier Excel");
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${_fileName(item, 'xlsx')}');
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: 'Fiche de stock — ${item.name}'));
  }
}
