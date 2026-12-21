import 'ecarte_prono_turf.dart';
import 'lecteur_site.dart';

// Numéros à ne pas jouer : uniquement les « Chevaux délaissés » de Prono Turf Gratuit.
class NumerosAEcarter {
  // estQuinte est conservé pour ne pas modifier l'appel dans accueil_screen.dart
  static Future<Set<int>> lire(
    InfoCourse course,
    DateTime date, {
    required bool estQuinte,
  }) async {
    final List<int> numeros = await EcartePronoTurf.lire(course, date);
    return numeros.toSet();
  }
}
