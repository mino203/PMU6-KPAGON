import 'ecarte_equidia.dart';
import 'lecteur_site.dart';

// Numéros à ne pas jouer : uniquement les « Délaissés » d'Equidia.
// iTurf n'est plus utilisé, pour ne retenir qu'un seul site.
class NumerosAEcarter {
  // estQuinte est conservé pour ne pas modifier l'appel dans accueil_screen.dart
  static Future<Set<int>> lire(
    InfoCourse course,
    DateTime date, {
    required bool estQuinte,
  }) async {
    return EcarteEquidia.lire(course, date);
  }
}
