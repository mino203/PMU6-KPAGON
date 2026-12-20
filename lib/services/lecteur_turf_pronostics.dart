import 'chargeur_page.dart';
import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';

// Turf-Pronostics : bloc « Notre pronostic » de la course du jour (provisoire).
// À ajuster quand le format exact du bloc sera connu.
class LecteurTurfPronostics implements LecteurPronostic {
  @override
  String get nomSite => 'Turf-Pronostics';

  @override
  Future<ResultatCourse> lire(
          InfoCourse course, DateTime date, String adresse) async =>
      resultatDePage(
        await lirePage(adresse, (html) => _extraire(html, course.reference),
            minimum: 3),
        minimum: 3,
      );

  // Cherche le bloc « Notre pronostic » et prend les numéros qui le suivent
  List<int>? _extraire(String html, String reference) {
    final String ref = reference.replaceAll(' ', '');
    if (ref.isNotEmpty &&
        !html.toUpperCase().replaceAll(' ', '').contains(ref.toUpperCase())) {
      return null;
    }

    final int debut = html.toLowerCase().indexOf('notre pronostic');
    if (debut < 0) return null;

    final String bloc = html.substring(debut, debut + 1500);
    final List<int> numeros = RegExp(r'\b(\d{1,2})\b')
        .allMatches(bloc)
        .map((m) => int.parse(m.group(1)!))
        .where((n) => n >= 1 && n <= 20)
        .toSet()
        .toList();
    return numeros.isEmpty ? null : numeros;
  }
}
