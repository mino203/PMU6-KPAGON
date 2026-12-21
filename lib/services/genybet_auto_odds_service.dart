import 'dart:convert';
import 'package:http/http.dart' as http;
import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';

// Cotes Genybet (dernier rapport « Live »). Ce fichier ne fait que les cotes,
// séparément des pronostics. Il accepte les différentes écritures possibles.
class GenybetAutoOddsService {
  String diagnostic = 'pas encore tentée';

  // Gardé pour compatibilité avec le planificateur (rien à charger ici)
  Future<void> charger() async {}

  static String _jourPmu(DateTime d) =>
      '${deux(d.day)}${deux(d.month)}${d.year}';

  static String _heure(DateTime d) => '${d.hour}h${deux(d.minute)}';

  // Adresse de la liste des partants, construite à partir de la date et de la référence (R1C4)
  Future<String?> adresseDe(InfoCourse course, DateTime date) async {
    final RegExpMatch? m = RegExp(
      r'R\s*(\d+)\s*C\s*(\d+)',
      caseSensitive: false,
    ).firstMatch(course.reference);

    if (m == null) {
      diagnostic = 'format référence invalide (${course.reference})';
      return null;
    }

    return 'https://offline.turfinfo.api.pmu.fr/rest/client/61/programme/'
        '${_jourPmu(date)}/R${m.group(1)}/C${m.group(2)}/participants';
  }

  // Lit une cote dans n'importe quelle écriture :
  // 4.5, 4,5, « 4 , 50 », 9/2 (cote anglaise), « <b>4,5</b> », espaces insécables...
  static double? lireCote(dynamic brut) {
    if (brut == null) return null;
    if (brut is num) return brut.toDouble();

    final String s = brut
        .toString()
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('\u00A0', ' ')
        .replaceAll('\u202F', ' ')
        .trim();

    final RegExpMatch? fraction =
        RegExp(r'(\d+(?:[.,]\d+)?)\s*/\s*(\d+(?:[.,]\d+)?)').firstMatch(s);
    if (fraction != null) {
      final double? a = _nombre(fraction.group(1)!);
      final double? b = _nombre(fraction.group(2)!);
      if (a == null || b == null || b == 0) return null;
      return a / b + 1; // 9/2 devient 5,5 en cote décimale
    }

    final RegExpMatch? nombre = RegExp(r'\d+(?:[.,]\d+)?').firstMatch(s);
    return nombre == null ? null : _nombre(nombre.group(0)!);
  }

  static double? _nombre(String texte) =>
      double.tryParse(texte.replaceAll(',', '.'));

  static int? _numeroDe(dynamic brut) {
    if (brut is int) return brut;
    if (brut is num) return brut.toInt();
    return int.tryParse(brut?.toString().trim() ?? '');
  }

  // Cherche la cote du participant : dernier rapport en direct, puis de référence,
  // puis une cote donnée directement.
  static double? _rapportDe(Map<String, dynamic> p) {
    for (final String cle in ['dernierRapportDirect', 'dernierRapportReference']) {
      final dynamic r = p[cle];
      if (r is Map && r['rapport'] != null) {
        final double? c = lireCote(r['rapport']);
        if (c != null) return c;
      }
    }
    for (final String cle in ['cote', 'rapport']) {
      final double? c = lireCote(p[cle]);
      if (c != null) return c;
    }
    return null;
  }

  Future<Map<int, double>?> lireCotes(InfoCourse course,
      {DateTime? date}) async {
    final DateTime d = date ?? DateTime.now();
    try {
      final String? url = await adresseDe(course, d);
      if (url == null) return null;

      final http.Response reponse = await http.get(
        Uri.parse(url),
        headers: const {
          'Accept': 'application/json',
          'User-Agent': 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36',
        },
      ).timeout(const Duration(seconds: 12));

      if (reponse.statusCode != 200 || reponse.body.trim().isEmpty) {
        diagnostic = 'flux indisponible (${reponse.statusCode} à ${_heure(d)})';
        return null;
      }

      final dynamic decode = jsonDecode(utf8.decode(reponse.bodyBytes));
      final List<dynamic>? participants = decode is Map<String, dynamic>
          ? decode['participants'] as List<dynamic>?
          : (decode is List<dynamic> ? decode : null);

      if (participants == null || participants.isEmpty) {
        diagnostic = 'aucun partant (${_heure(d)})';
        return null;
      }

      int avecCote = 0;
      final Map<int, double> res = {};
      for (final dynamic p in participants) {
        if (p is! Map<String, dynamic>) continue;

        final String statut = (p['statut'] ?? '').toString().toUpperCase();
        if (statut.contains('NON_PARTANT')) continue;

        final int? numero = _numeroDe(p['numPmu'] ?? p['numero']);
        if (numero == null || numero < 1 || numero > 25) continue;

        final double? cote = _rapportDe(p);
        if (cote != null) avecCote++;
        if (cote != null && cote >= 1.0) res[numero] = cote;
      }

      diagnostic = res.isEmpty
          ? 'Live : ${participants.length} partants, $avecCote avec cote, '
              '0 retenue (${_heure(d)})'
          : '${res.length} cotes Live sur ${participants.length} partants '
              '(${_heure(d)})';
      return res;
    } catch (e) {
      diagnostic = 'erreur : $e';
      return null;
    }
  }
}
