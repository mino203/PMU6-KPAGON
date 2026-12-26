import '../models/site.dart';
import 'chargeur_page.dart';
import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';

// Fréquence Turf : pronostic Quinté du jour.
// L'adresse change chaque jour : elle est construite à partir de la date,
// avec repli sur le prono statistique si l'article principal n'est pas publié.
class LecteurFrequenceTurf implements LecteurPronostic {
  static const String _baseEditorial =
      'https://frequence-turf.fr/pronostic-pour-le-quinte-du-';
  static const String _baseStatistique =
      'https://frequence-turf.fr';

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
    final String jourStr = date.day == 1 ? '1er' : '${date.day}';
    final String suffixeDate =
        '${_jours[date.weekday - 1]}-$jourStr-${_mois[date.month - 1]}-${date.year}/';

    // 1. Tentative sur le pronostic éditorial principal
    final String urlEditorial = '$_baseEditorial$suffixeDate';
    final List<int>? pronoEditorial = await lirePage(urlEditorial, _extraire);
    if (pronoEditorial != null && pronoEditorial.length >= 5) {
      return resultatDePage(pronoEditorial);
    }

    // 2. Repli sur le prono statistique du jour (publié 7j/7, même le lundi)
    final String urlStat = '$_baseStatistique$suffixeDate';
    return resultatDePage(await lirePage(urlStat, _extraire));
  }

  // Numéros des chevaux : motifs « N – Nom » dans le corps de l'article
  List<int>? _extraire(String html) {
    // On cible le contenu principal de l'article pour éviter les menus/pieds de page
    String zone = html;
    final int debut = html.indexOf('entry-content');
    if (debut != -1) {
      zone = html.substring(debut);
      final int fin = zone.indexOf('Sur le même thème');
      if (fin != -1) {
        zone = zone.substring(0, fin);
      }
    }

    // Nettoyer les balises HTML pour lire « N – Nom » quel que soit le tag (h2, h3, p, strong)
    final String textePropre = zone
        .replaceAll(RegExp(r'<[^>]+>'), '\n')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&#8211;', '–')
        .replaceAll('&#8212;', '—');

    final Iterable<RegExpMatch> matchs = RegExp(
      r'(?:^|\n)\s*(\d{1,2})\s*[–—-]\s*[A-ZÀ-Ÿ][a-zà-ÿA-ZÀ-Ÿ\s\x27-]{2,}',
    ).allMatches(textePropre);

    final List<int> numeros = [];
    for (final RegExpMatch m in matchs) {
      final int n = int.parse(m.group(1)!);
      if (n >= 1 && n <= 20 && !numeros.contains(n)) {
        numeros.add(n);
      }
    }

    if (numeros.isEmpty) return null;
    return numeros.take(8).toList();
  }
}
