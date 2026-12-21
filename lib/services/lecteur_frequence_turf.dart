import '../models/site.dart';
import 'chargeur_page.dart';
import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';

// Fréquence Turf : pronostic Quinté du jour.
// Pas de publication le lundi. L'adresse change chaque jour : elle est construite
// à partir de la date, l'adresse enregistrée pour le site n'est pas utilisée.
class LecteurFrequenceTurf implements LecteurPronostic {
  static const String _base =
      'https://frequence-turf.fr/pronostic-pour-le-quinte-du-';

  static const List<String> _jours = [
    'lundi',
    'mardi',
    'mercredi',
    'jeudi',
    'vendredi',
    'samedi',
    'dimanche',
  ];

  static const List<String> _mois = [
    'janvier',
    'fevrier',
    'mars',
    'avril',
    'mai',
    'juin',
    'juillet',
    'aout',
    'septembre',
    'octobre',
    'novembre',
    'decembre',
  ];

  @override
  String get nomSite => 'Fréquence Turf';

  @override
  Future<ResultatCourse> lire(
      InfoCourse course, DateTime date, String adresse) async {
    // Pas de publication le lundi : on ne consulte pas le site
    if (date.weekday == DateTime.monday) {
      return ResultatCourse(EtatSite.accessibleSansPronostic);
    }

    final String url = '$_base'
        '${_jours[date.weekday - 1]}-${date.day}-'
        '${_mois[date.month - 1]}-${date.year}/';

    return resultatDePage(await lirePage(url, _extraire));
  }

  // Numéros des chevaux : titres « ### N – Nom », dans l'ordre de la sélection
  List<int>? _extraire(String html) {
    final Iterable<RegExpMatch> titres = RegExp(
      r'<h3[^>]*>\s*(?:<[^>]+>\s*)*(\d{1,2})\s*[–-]',
      caseSensitive: false,
    ).allMatches(html);

    final List<int> numeros = [];
    for (final RegExpMatch m in titres) {
      final int n = int.parse(m.group(1)!);
      if (n >= 1 && n <= 20 && !numeros.contains(n)) numeros.add(n);
    }
    if (numeros.isEmpty) return null;
    return numeros.take(9).toList();
  }
}
