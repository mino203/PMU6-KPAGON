import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';

// Service dédié aux cotes Genybet, séparé des pronostics.
// Chaque course (référence LONACI, ex. R4C3) garde son adresse pour la journée :
// la recherche dans le programme n'est faite qu'une fois, puis les rafraîchissements
// relisent directement la page de la course.
class GenybetAutoOddsService {
  static const String _cleStockage = 'adresses_genybet_v1';

  final Map<String, String> _adresses = {};
  bool _charge = false;

  // Message de diagnostic, affiché dans l'appui long sur les repères 1 à 4
  String diagnostic = 'pas encore tentée';

  Future<void> charger() async {
    if (_charge) return;
    _charge = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? brut = prefs.getString(_cleStockage);
      if (brut == null) return;
      final Map<String, dynamic> m = jsonDecode(brut) as Map<String, dynamic>;
      m.forEach((k, v) {
        if (v is String) _adresses[k] = v;
      });
    } catch (_) {}
  }

  Future<void> _sauver() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cleStockage, jsonEncode(_adresses));
    } catch (_) {}
  }

  static String _jourTexte(DateTime d) =>
      '${deux(d.day)}-${deux(d.month)}-${d.year}';

  static String _heure(DateTime d) => '${d.hour}h${deux(d.minute)}';

  // Adresse de la course pour la journée, retrouvée à partir de la référence LONACI
  Future<String?> adresseDe(InfoCourse course, DateTime date) async {
    if (course.reference.isEmpty) {
      diagnostic = 'référence vide';
      return null;
    }
    final String jour = _jourTexte(date);
    final String cle = '$jour|${course.reference}';
    final String? memo = _adresses[cle];
    if (memo != null) return memo;

    // Les adresses des jours précédents ne servent plus
    _adresses.removeWhere((k, _) => !k.startsWith('$jour|'));

    final String programme;
    try {
      programme = await telecharger('https://www.genybet.fr/reunions/$jour');
    } catch (_) {
      diagnostic = 'programme indisponible (${_heure(date)})';
      return null;
    }

    final String cibleRef = normaliser(course.reference).replaceAll(' ', '');
    final String cibleNom = normaliser(course.nom);
    final RegExp lien = RegExp(
      r'<a[^>]*href="([^"]*courses/[^"]+)"[^>]*>(.*?)</a>',
      caseSensitive: false,
      dotAll: true,
    );

    for (final RegExpMatch m in lien.allMatches(programme)) {
      final String href = m.group(1)!;
      final String libelle = normaliser(sansBalises(m.group(2)!));
      final String hrefNorm = normaliser(href).replaceAll(' ', '');
      final bool parRef = cibleRef.isNotEmpty &&
          (libelle.replaceAll(' ', '').contains(cibleRef) ||
              hrefNorm.contains(cibleRef));
      final bool parNom = cibleNom.isNotEmpty && libelle.contains(cibleNom);
      if (parRef || parNom) {
        final String url = href.startsWith('http')
            ? href
            : 'https://www.genybet.fr${href.startsWith('/') ? '' : '/'}$href';
        _adresses[cle] = url;
        await _sauver();
        return url;
      }
    }

    diagnostic = 'aucun lien pour ${course.reference} (${_heure(date)})';
    return null;
  }
    // Cotes de la course (numéro -> cote), lues dans la colonne « Live »
  Future<Map<int, double>?> lireCotes(InfoCourse course,
      {DateTime? date}) async {
    final DateTime d = date ?? DateTime.now();
    try {
      final String? url = await adresseDe(course, d);
      if (url == null) return null;

      final String page = await telecharger(url);
      if (page.trim().isEmpty) {
        diagnostic = 'page vide (${_heure(d)})';
        return null;
      }

      final List<List<String>> lignes = lignesTableau(page);

      // « Live » est repérée dans l'en-tête ; à défaut, 10e colonne (index 9)
      int colonne = 9;
      for (final List<String> c in lignes) {
        final int i = c.map(normaliser).toList().indexOf('live');
        if (i >= 0) {
          colonne = i;
          break;
        }
      }

      final Map<int, double> res = {};
      for (final List<String> c in lignes) {
        if (colonne >= c.length) continue;
        final int? numero = int.tryParse(c[0].trim());
        if (numero == null || numero < 1 || numero > 20) continue;
        if (normaliser(c.join(' ')).contains('non partant')) continue;

        final RegExpMatch? m =
            RegExp(r'\d+(?:[.,]\d+)?').firstMatch(c[colonne]);
        if (m == null) continue;
        final double? cote =
            double.tryParse(m.group(0)!.replaceAll(',', '.'));
        if (cote != null && cote >= 1.0) res[numero] = cote;
      }

      diagnostic = res.isEmpty
          ? 'colonne Live : 0 cote (${_heure(d)})'
          : '${res.length} cotes Live à ${_heure(d)}';
      return res;
    } catch (e) {
      diagnostic = 'erreur : $e';
      return null;
    }
  }
}
