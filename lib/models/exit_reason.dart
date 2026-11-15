/// Motif de sortie de sujets (vente, réforme, don…) — référentiel géré par l'admin, choisi par
/// le rédacteur dans la section « Sorties de sujets » du rapport journalier.
class ExitReason {
  final String? id;
  final String name;
  final bool isActive;

  ExitReason({this.id, required this.name, this.isActive = true});

  Map<String, dynamic> toMap() => {'name': name, 'isActive': isActive};

  factory ExitReason.fromMap(Map<String, dynamic> map) {
    return ExitReason(
      id: map['_id'] as String?,
      name: map['name'] as String? ?? '',
      isActive: map['isActive'] as bool? ?? true,
    );
  }
}
