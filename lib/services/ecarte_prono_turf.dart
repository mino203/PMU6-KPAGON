import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';

// Prono Turf Gratuit : ligne « Chevaux délaissés » de la synthèse de la presse,
// dans l'article du pronostic quinté du jour. Le lien est trouvé sur la page d'accueil,
// car la forme de l'adresse change d'un jour à l'autre.
class EcartePronoTurf {
  static const String _accueil = 'https://prono-turf-gratuit.fr/';
  static const String _libelle = 'Chevaux délaissés';

  static const List<String> _jours = [
    'lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche',
  ];

  static const List<String> _mois = [
    'janvier', 'fevrier', 'mars', 'avril', 'mai', 'juin', 'juillet',
    'aout', 'septembre', 'octobre', 'novembre', 'decembre',
  ];

  static Future<List<int>> lire(InfoCourse course, DateTime date) async {
    try {
      final String accueil = await telecharger(_accueil);
      final String suffixe = 'quinte-du-${_jours[date.weekday - 1]}-'
          '${deux(date.day)}-${_mois[date.month - 1]}-${date.year}';

      // Lien de l'article du jour (hors rubrique presse)
      final RegExpMatch? lien = RegExp(
        r'https://prono-turf-gratuit\.fr/pronostic-quinte-pmu/[^"\s<>]*'
        '${RegExp.escape(suffixe)}/?',
        caseSensitive: false,
      ).firstMatch(accueil);
      if (lien == null) return const [];

      final String texte = sansBalises(await telecharger(lien.group(0)!));
      final int debut = texte.indexOf(_libelle);
      if (debut < 0) return const [];

      int fin = texte.indexOf('Pour découvrir', debut);
      if (fin < 0) fin = debut + 200;
      fin = fin.clamp(0, texte.length);

      final String bloc = texte.substring(debut + _libelle.length, fin);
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
