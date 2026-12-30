import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

// Configuration des SMS. Elle est lue par le code natif Android (RecepteurSms),
// qui répond même lorsque l'application est fermée.
class ConfigSms {
  ConfigSms._();

  static const String _cleConfig = 'sms_config_v1';
  static const String _cleLignes = 'sms_lignes_v1';
  static const int _joursValidite = 7;

  static Future<Map<String, dynamic>> _lire() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? brut = prefs.getString(_cleConfig);
    if (brut == null) return <String, dynamic>{};
    return Map<String, dynamic>.from(jsonDecode(brut) as Map);
  }

  static Future<void> _ecrire(Map<String, dynamic> valeur) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cleConfig, jsonEncode(valeur));
  }

  // Liste des numéros enregistrés
  static Future<List<String>> numeros() async {
    final Map<String, dynamic> c = await _lire();
    return List<String>.from(c['numeros'] as List? ?? const []);
  }

  // Remplace la liste entière (ajout, suppression et modification)
  static Future<void> enregistrerNumeros(List<String> numeros) async {
    final Map<String, dynamic> c = await _lire();
    c['numeros'] = numeros;
    await _ecrire(c);
  }

  // Nouveau code SMS, valable 7 jours à partir de la date de début choisie
  static Future<void> renouvelerCode(String code, DateTime debut) async {
    final Map<String, dynamic> c = await _lire();
    final DateTime jourDebut = DateTime(debut.year, debut.month, debut.day);
    final DateTime fin = jourDebut.add(const Duration(days: _joursValidite));
    c['code'] = code;
    c['fin_ms'] = fin.millisecondsSinceEpoch;
    await _ecrire(c);
  }

  // Code SMS actuel (null si aucun)
  static Future<String?> code() async {
    final Map<String, dynamic> c = await _lire();
    return c['code'] as String?;
  }

  // Date de fin de validité du code SMS (null si aucun)
  static Future<DateTime?> finCode() async {
    final Map<String, dynamic> c = await _lire();
    final int? ms = c['fin_ms'] as int?;
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  // Lignes à envoyer en réponse. Chaque clé est « DM », « 45 » ou « H1 »,
  // avec la liste des numéros à plat. À appeler à chaque nouvelle synthèse.
  static Future<void> mettreAJourLignes(Map<String, List<int>> lignes) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cleLignes, jsonEncode(lignes));
  }
}
