import 'chargeur_page.dart';
import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';

// Le Boss du Turf : pronostic libre « Sélection 2sur4 : 7-14-15-16 ».
// L'adresse de l'article du jour est construite à partir de la date.
// On ne lit que cette ligne, sans compléter ni ajouter de numéros.
class LecteurLeBossDuTurf implements LecteurPronostic {
  static const String _base = 'https://www.lebossduturf.com';

  static const List<String> _jours = [
    'lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche',
  ];

  static const List<String> _mois = [
    'janvier', 'fevrier', 'mars', 'avril', 'mai', 'juin', 'juillet',
    'aout', 'septembre', 'octobre', 'novembre', 'decembre',
  ];

  @override
  String get nomSite => 'Le Boss du Turf';

  @override
  Future<ResultatCourse> lire(
          InfoCourse course, DateTime date, String adresse) async =>
      resultatDePage(
        await lirePage(_adresseDuJour(date), _extraire, minimum: 3),
        minimum: 3,
      );

  // Exemple : https://www.lebossduturf.com/2026/12/lundi-21-decembre-2026.html?m=1
  String _adresseDuJour(DateTime d) {
    final String jour = _jours[d.weekday - 1];
    final String mois = _mois[d.month - 1];
    final String dd = d.day.toString().padLeft(2, '0');
    final String mm = d.month.toString().padLeft(2, '0');
    return '$_base/${d.year}/$mm/$jour-$dd-$mois-${d.year}.html?m=1';
  }

  // Repère « Sélection 2sur4 » puis les numéros qui suivent, même si du
  // balisage HTML (<b>, <span>…) ou des espaces se trouvent entre les deux.
  List<int>? _extraire(String html) {
    final RegExpMatch? m = RegExp(
      r'S(?:&eacute;|é|e)lection\s*2\s*sur\s*4[^0-9\n]{0,60}?((?:\d{1,2}\s*-\s*)*\d{1,2})',
      caseSensitive: false,
    ).firstMatch(html);
    if (m == null) return null;

    final List<int> numeros = RegExp(r'\d{1,2}')
        .allMatches(m.group(1)!)
        .map((x) => int.parse(x.group(0)!))
        .toList();
    return numeros.isEmpty ? null : numeros;
  }
}
