import 'package:flutter/material.dart';
import '../models/exit_reason.dart';
import '../services/mongo_service.dart';
import '../utils/daily_report_colors.dart';
import '../widgets/daily_report_widgets.dart';

/// Référentiel des motifs de sortie de sujets (vente, réforme, don…) — admin uniquement. Le
/// rédacteur choisit dedans dans la section « Sorties de sujets » du rapport journalier ;
/// renommer ou supprimer un motif ne modifie jamais les rapports déjà saisis (nom dénormalisé).
class AdminExitReasonsScreen extends StatefulWidget {
  const AdminExitReasonsScreen({super.key});

  @override
  State<AdminExitReasonsScreen> createState() => _AdminExitReasonsScreenState();
}

class _AdminExitReasonsScreenState extends State<AdminExitReasonsScreen> {
  final MongoService _mongoService = MongoService();
  List<ExitReason> _reasons = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final reasons = await _mongoService.getExitReasons();
    if (!mounted) return;
    setState(() {
      _reasons = reasons;
      _loading = false;
    });
  }

  void _showEditDialog({ExitReason? existing}) {
    final nameController = TextEditingController(text: existing?.name ?? '');
    bool isActive = existing?.isActive ?? true;
    String? error;
    // Pendant l'enregistrement : bouton remplacé par un indicateur, boutons désactivés et
    // fenêtre non fermable — impossible de cliquer deux fois (doublon de motif).
    bool saving = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => PopScope(
          canPop: !saving,
          child: AlertDialog(
          title: Text(existing == null ? 'Nouveau motif de sortie' : 'Modifier le motif'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Nom (ex. Vente, Réforme)'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Actif'),
                subtitle: const Text('Un motif inactif n\'est plus proposé dans le rapport'),
                value: isActive,
                activeThumbColor: DailyReportColors.green700,
                onChanged: (v) => setDialogState(() => isActive = v),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(error!, style: TextStyle(color: Colors.red.shade700, fontSize: 12.5)),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: const Text('Annuler'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: DailyReportColors.green700,
                foregroundColor: Colors.white,
                disabledBackgroundColor: DailyReportColors.green700.withValues(alpha: 0.6),
              ),
              onPressed: saving
                  ? null
                  : () async {
                      final name = nameController.text.trim();
                      if (name.isEmpty) {
                        setDialogState(() => error = 'Le nom est obligatoire.');
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        error = null;
                      });
                      // Au moins 600 ms : sur un réseau rapide l'indicateur ne ferait que clignoter.
                      final minDisplay = Future<void>.delayed(const Duration(milliseconds: 600));
                      final result = await _mongoService.saveExitReason(
                        ExitReason(id: existing?.id, name: name, isActive: isActive),
                      );
                      await minDisplay;
                      if (!context.mounted) return;
                      if (result != null) {
                        setDialogState(() {
                          saving = false;
                          error = result;
                        });
                        return;
                      }
                      Navigator.pop(context);
                      _load();
                    },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Enregistrer'),
            ),
          ],
        ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(ExitReason reason) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer ce motif ?'),
        content: Text(
          '« ${reason.name} » ne sera plus proposé. Les rapports déjà saisis gardent ce motif. '
          'Pour seulement le masquer, désactivez-le plutôt.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Supprimer', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _mongoService.deleteExitReason(reason.id!);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DailyReportColors.surface,
      appBar: dailyReportAppBar('Motifs de sortie', subtitle: 'Ventes, réformes… des sujets'),
      floatingActionButton: FloatingActionButton(
        backgroundColor: DailyReportColors.green700,
        onPressed: () => _showEditDialog(),
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: DailyReportColors.green700))
          : _reasons.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Aucun motif. Ajoutez-en avec le bouton + (ex. Vente, Réforme).',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade500),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _reasons.length,
                  itemBuilder: (context, i) {
                    final r = _reasons[i];
                    final color = r.isActive ? DailyReportColors.green700 : Colors.grey.shade500;
                    return DailyReportCard(
                      accentColor: color,
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.logout_rounded, color: color),
                          title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: r.isActive
                              ? null
                              : Text('Inactif', style: TextStyle(color: Colors.grey.shade500)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.edit, size: 18, color: DailyReportColors.green700),
                                onPressed: () => _showEditDialog(existing: r),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                onPressed: () => _confirmDelete(r),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
    );
  }
}
