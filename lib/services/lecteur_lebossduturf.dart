import 'chargeur_page.dart';
import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';

// Le Boss du Turf : pronostic libre « Sélection 2sur4 : 7-14-15-16 ».
// On ne lit que cette ligne, sans compléter ni ajouter de numéros.
class LecteurLeBossDuTurf implements LecteurPronostic {
  @override
  String get nomSite => 'Le Boss du Turf';

  @override
  Future<ResultatCourse> lire(
          InfoCourse course, DateTime date, String adresse) async =>
      resultatDePage(
        await lirePage(adresse, _extraire, minimum: 3),
        minimum: 3,
      );

  // Repère la ligne « Sélection 2sur4 » (ou « 2 sur 4 ») et renvoie ses numéros
  List<int>? _extraire(String html) {
    final RegExpMatch? m = RegExp(
      r'S[ée]lection\s*2\s*sur\s*4\s*:?\s*([\d\s\-]+)',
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
