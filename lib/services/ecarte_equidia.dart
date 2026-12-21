import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';

// Equidia : bloc « Délaissés » de la course, construit à partir de la date
// et de la référence LONACI (par exemple R1C4).
class EcarteEquidia {
  static const String _libelle = 'Délaissés :';

  static Future<List<int>> lire(InfoCourse course, DateTime date) async {
    final RegExpMatch? ref =
        RegExp(r'^(R\d+)(C\d+)$').firstMatch(course.reference);
    if (ref == null) return const [];

    final String adresse = 'https://www.equidia.fr/courses/'
        '${date.year}-${deux(date.month)}-${deux(date.day)}/'
        '${ref[1]}/${ref[2]}';

    try {
      final String texte = sansBalises(await telecharger(adresse));
      final int debut = texte.indexOf(_libelle);
      if (debut < 0) return const [];

      int fin = texte.indexOf('Notre avis', debut);
      if (fin < 0) fin = debut + 200;
      fin = fin.clamp(0, texte.length);

      final String bloc =
          texte.substring(debut + _libelle.length, fin);
      return RegExp(r'\b\d{1,2}\b')
          .allMatches(bloc)
          .map((m) => int.parse(m.group(0)!))
          .toSet()
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
