import 'chargeur_page.dart';
import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';

// Prono-Turf-Gratuit : pronostic Quinté gratuit du jour.
// L'URL quotidienne varie selon le jour (4 bases gratuites certains jours,
// prono complet en 8 chevaux les mercredis/vendredis/dimanches, ou synthèse presse).
class LecteurPronoTurfGratuit implements LecteurPronostic {
  static const String _base = 'https://prono-turf-gratuit.fr';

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
  String get nomSite => 'Prono-Turf-Gratuit';

  @override
  Future<ResultatCourse> lire(
      InfoCourse course, DateTime date, String adresse) async {
    final String jour = _jours[date.weekday - 1];
    final String mois = _mois[date.month - 1];
    final String d = '${date.day}';
    final String dd = date.day.toString().padLeft(2, '0');
    final String suffixe = '$jour-$d-$mois-${date.year}/';
    final String suffixePad = '$jour-$dd-$mois-${date.year}/';

    // Adresses réelles du site : …/pronostic-quinte-pmu/base-solide-et-tocard-du-jour-quinte-du-samedi-26-decembre-2026/
    final List<String> urlsCandidates = [
      '$_base/pronostic-quinte-pmu/base-solide-et-tocard-du-jour-quinte-du-$suffixe',
      '$_base/pronostic-quinte-pmu/base-solide-et-tocard-du-jour-quinte-du-$suffixePad',
      'https://prono-turf-gratuit.fr',
    ];

    for (final String url in urlsCandidates) {
      final PageLue page = await lirePage(url, _extraire, minimum: 4);
      if (page.numeros.length >= 4) {
        return resultatDePage(page, minimum: 4);
      }
    }

    return resultatDePage(const PageLue(false, []), minimum: 4);
  }

  List<int>? _extraire(String html) {
    String zone = html;
    final int debut = html.indexOf('entry-content');
    if (debut != -1) {
      zone = html.substring(debut);
      final int fin = zone.indexOf('TUYAUX VIP');
      if (fin != -1) {
        zone = zone.substring(0, fin);
      }
    }

    final String texte = zone
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll(RegExp(r'\s+'), ' ');

    // 1. Recherche d'une suite explicite séparée par des tirets (ex: 14 - 12 - 5 - 7)
    final Iterable<RegExpMatch> suites = RegExp(
      r'\b(\d{1,2}(?:\s*-\s*\d{1,2}){3,8})\b',
    ).allMatches(texte);

    for (final RegExpMatch m in suites) {
      final List<int> nums = RegExp(r'\d{1,2}')
          .allMatches(m.group(1)!)
          .map((x) => int.parse(x.group(0)!))
          .where((n) => n >= 1 && n <= 20)
          .toList();
      final List<int> uniques = [];
      for (final int n in nums) {
        if (!uniques.contains(n)) uniques.add(n);
      }
      if (uniques.length >= 4) {
        return uniques.take(8).toList();
      }
    }

    // 2. Repli : extraction des numéros cités sous forme (n°14) ou N° 14
    final Iterable<RegExpMatch> mentions = RegExp(
      r'(?:n°|numéro)\s*(\d{1,2})\b',
      caseSensitive: false,
    ).allMatches(texte);

    final List<int> depuisMentions = [];
    for (final RegExpMatch m in mentions) {
      final int n = int.parse(m.group(1)!);
      if (n >= 1 && n <= 20 && !depuisMentions.contains(n)) {
        depuisMentions.add(n);
      }
    }

    if (depuisMentions.length >= 4) {
      return depuisMentions.take(8).toList();
    }

    return null;
  }
}
