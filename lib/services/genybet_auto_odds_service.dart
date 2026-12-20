import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';

class GenybetAutoOddsService {
  static const String _cleStockage = 'adresses_genybet_v2';

  final Map<String, String> _adresses = {};
  bool _charge = false;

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

  static String _jourPmu(DateTime d) =>
      '${deux(d.day)}${deux(d.month)}${d.year}';

  static String _heure(DateTime d) => '${d.hour}h${deux(d.minute)}';

  Future<String?> adresseDe(InfoCourse course, DateTime date) async {
    if (course.reference.isEmpty) {
      diagnostic = 'référence vide';
      return null;
    }
    final String jour = _jourPmu(date);
    final String cle = '$jour|${course.reference}';
    final String? memo = _adresses[cle];
    if (memo != null) return memo;

    _adresses.removeWhere((k, _) => !k.startsWith('$jour|'));

    final RegExpMatch? m = RegExp(
      r'R\s*(\d+)\s*C\s*(\d+)',
      caseSensitive: false,
    ).firstMatch(course.reference);

    if (m == null) {
      diagnostic = 'format référence invalide (${course.reference})';
      return null;
    }

    final String r = m.group(1)!;
    final String c = m.group(2)!;
    final String url =
        'https://pmu.fr';

    _adresses[cle] = url;
    await _sauver();
    return url;
  }

  Future<Map<int, double>?> lireCotes(InfoCourse course,
      {DateTime? date}) async {
    final DateTime d = date ?? DateTime.now();
    try {
      final String? url = await adresseDe(course, d);
      if (url == null) return null;

      final http.Response reponse = await http.get(
        Uri.parse(url),
        headers: {
          'Accept': 'application/json',
          'User-Agent': 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36',
        },
      ).timeout(const Duration(seconds: 12));

      if (reponse.statusCode != 200 || reponse.body.trim().isEmpty) {
        diagnostic = 'flux indisponible (${reponse.statusCode} à ${_heure(d)})';
        return null;
      }

      final dynamic decode = jsonDecode(utf8.decode(reponse.bodyBytes));
      final List<dynamic>? participants =
          decode is Map<String, dynamic> ? decode['participants'] as List<dynamic>? : null;

      if (participants == null || participants.isEmpty) {
        diagnostic = 'aucun partant (${_heure(d)})';
        return null;
      }

      final Map<int, double> res = {};
      for (final dynamic p in participants) {
        if (p is! Map<String, dynamic>) continue;

        final String statut = (p['statut'] ?? '').toString().toUpperCase();
        if (statut.contains('NON_PARTANT')) continue;

        final dynamic numBrut = p['numPmu'];
        final int? numero =
            numBrut is int ? numBrut : int.tryParse(numBrut?.toString() ?? '');
        if (numero == null || numero < 1 || numero > 25) continue;

        double? cote;
        final dynamic direct = p['dernierRapportDirect'];
        final dynamic reference = p['dernierRapportReference'];

        if (direct is Map<String, dynamic> && direct['rapport'] != null) {
          cote = (direct['rapport'] as num).toDouble();
        } else if (reference is Map<String, dynamic> &&
            reference['rapport'] != null) {
          cote = (reference['rapport'] as num).toDouble();
        }

        if (cote != null && cote >= 1.0) {
          res[numero] = cote;
        }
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
