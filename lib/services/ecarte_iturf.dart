import 'lecteur_pronostic.dart';

// iTurf : interdits saisis par les internautes pour le quinté du jour.
// Retourne numéro -> nombre de votes. Les chevaux à 0 vote sont ignorés.
class EcarteIturf {
  static const String _adresse =
      'https://www.iturf.fr/pronostic/interdits-quinte.php';

  static Future<Map<int, int>> lire() async {
    try {
      final String html = await telecharger(_adresse);
      final Map<int, int> votes = {};
      for (final List<String> ligne in lignesTableau(html)) {
        if (ligne.length < 3) continue;
        final int? numero = int.tryParse(ligne[0].trim());
        final int? nombre = int.tryParse(ligne[2].trim());
        if (numero == null || nombre == null || nombre < 1) continue;
        votes[numero] = nombre;
      }
      return votes;
    } catch (_) {
      return {};
    }
  }
}
