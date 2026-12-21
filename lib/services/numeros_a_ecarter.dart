import 'ecarte_equidia.dart';
import 'ecarte_iturf.dart';
import 'lecteur_site.dart';

// Numéros à ne pas jouer.
// Règle : un numéro est écarté si l'un des deux sites le barre.
class NumerosAEcarter {
  // Nombre minimum de votes pour qu'un interdit iTurf soit retenu
  static const int seuilVotesIturf = 2;

  // estQuinte : la liste iTurf ne concerne que le quinté du jour
  static Future<Set<int>> lire(
    InfoCourse course,
    DateTime date, {
    required bool estQuinte,
  }) async {
    final Set<int> resultat = {};

    if (estQuinte) {
      final Map<int, int> votes = await EcarteIturf.lire();
      votes.forEach((numero, nombre) {
        if (nombre >= seuilVotesIturf) resultat.add(numero);
      });
    }

    resultat.addAll(await EcarteEquidia.lire(course, date));
    return resultat;
  }
}
