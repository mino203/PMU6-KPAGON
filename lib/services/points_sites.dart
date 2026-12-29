import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'lecteur_site.dart';

class PointsSites extends ChangeNotifier {
  PointsSites._();

  static final PointsSites instance = PointsSites._();

  static const String _cle = 'points_v2';
  static const String _cleLectures = 'lectures_v1';
  static const int _coursesCycle = 18;
  static const int _coursesAmorcage = 14;
  static const int _nombreRetenus = 3;
  static const int _minimumConnexion = 3;
  static const int _minimumProno = 6;
  static const int _coupsAvantMiseDeCote = 4;

  // Nouveau tiercé : 18 cases par site (une par course), 3 sites retenus
  static const int _nombreTierce = 3;

  final Map<String, int> _points = {};
  final Map<String, int> _connexions = {};
  final Set<String> _connexionsFaites = {};
  final Map<String, int> _couches = {};
  final Set<String> _sollicites = {};
  final Map<String, List<int>> _pronos = {};
  final Map<String, List<int>> _lectures = {};
  final Set<String> _comptees = {};
  final Set<String> _sitesVus = {};
  // Case vide : course non jouée ou sans pronostic (affichée blanche, jamais 0)
  static const int _caseVide = -1;
  int _nbCourses = 0;
  // Remise à zéro unique des cases (anciens 0 enregistrés par erreur)
  bool _casesRemisesV2 = true;
  int _nbAmorce = 0;
  List<String>? _retenus;
  bool _premierCycle = true;
  bool _charge = false;
  final Map<String, List<int>> _cases = {};
  // Taux par site et par rang : [nombre de citations, nombre de réussites dans le top 3]
  final Map<String, List<int>> _statsRangs = {};
  List<String> _tierceRetenus = const [];

  int points(String site) => _points[site] ?? 0;

  int reponses(String site) => _connexions[site] ?? 0;

  int couches(String site) => _couches[site] ?? 0;

  bool misDeCote(String site) =>
      couches(site) >= _coupsAvantMiseDeCote && reponses(site) == 0;

  List<int>? pronoDu(String reference, String site) =>
      _pronos['${dateDuJour()}|$reference|$site'];

  List<int>? lectureDu(String reference, String site) =>
      _lectures['${dateDuJour()}|$reference|$site'];

  bool get selectionFaite =>
      _retenus != null && _sitesVus.length > _nombreRetenus;

  bool estRetenu(String site) {
    if (_retenus == null || _sitesVus.length <= _nombreRetenus) return true;
    return _retenus!.contains(site);
  }

  Future<void> charger() async {
    bool remiseCases = false;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? brut = prefs.getString(_cle);
      if (brut != null) {
        final Map<String, dynamic> m = jsonDecode(brut) as Map<String, dynamic>;
        _points
          ..clear()
          ..addAll(Map<String, int>.from(m['points'] as Map));
        _connexions
          ..clear()
          ..addAll(Map<String, int>.from(m['connexions'] as Map? ?? {}));
        _connexionsFaites
          ..clear()
          ..addAll(List<String>.from(m['connexionsFaites'] as List? ?? const []));
        _couches
          ..clear()
          ..addAll(Map<String, int>.from(m['couches'] as Map? ?? {}));
        _sollicites
          ..clear()
          ..addAll(List<String>.from(m['sollicites'] as List? ?? const []));
        _pronos
          ..clear()
          ..addAll((m['pronos'] as Map).map((k, v) =>
              MapEntry(k as String, List<int>.from(v as List))));
        _comptees
          ..clear()
          ..addAll(List<String>.from(m['comptees'] as List));
        _sitesVus
          ..clear()
          ..addAll(List<String>.from(m['sitesVus'] as List));
        _nbCourses = m['nbCourses'] as int? ?? 0;
        _nbAmorce = m['nbAmorce'] as int? ?? _nbCourses;
        final dynamic r = m['retenus'];
        _retenus = r == null ? null : List<String>.from(r as List);
        _premierCycle = m['premierCycle'] as bool? ?? (_retenus == null);
        _cases
          ..clear()
          ..addAll((m['cases'] as Map? ?? {}).map((k, v) =>
              MapEntry(k as String, List<int>.from(v as List))));
        _tierceRetenus =
            List<String>.from(m['tierceRetenus'] as List? ?? const []);
        _statsRangs
          ..clear()
          ..addAll((m['statsRangs'] as Map? ?? {}).map((k, v) =>
              MapEntry(k as String, List<int>.from(v as List))));
        _casesRemisesV2 = m['casesRemisesV2'] as bool? ?? false;
        if (!_casesRemisesV2) {
          // Remise à zéro unique : les cases déjà enregistrées (dont les 0 erronés) repartent vides
          _cases.clear();
          _casesRemisesV2 = true;
          remiseCases = true;
        }
      }
    } catch (_) {}
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? brutL = prefs.getString(_cleLectures);
      if (brutL != null) {
        final Map<String, dynamic> l = jsonDecode(brutL) as Map<String, dynamic>;
        _lectures
          ..clear()
          ..addAll((l['lectures'] as Map? ?? {}).map((k, v) =>
              MapEntry(k as String, List<int>.from(v as List))));
      }
    } catch (_) {}
    _charge = true;
    if (remiseCases) await _sauver();
    notifyListeners();
  }

  Future<void> enregistrerProno(
      String reference, String site, List<int> numeros) async {
    if (reference.isEmpty || numeros.length < 6) return;
    _sitesVus.add(site);
    _pronos['${dateDuJour()}|$reference|$site'] = numeros.take(6).toList();
    await _sauver();
  }

  Future<void> enregistrerLecture(
      String reference, String site, List<int> numeros) async {
    if (reference.isEmpty || numeros.length < _minimumConnexion) return;
    final String cle = '${dateDuJour()}|$reference|$site';
    final List<int>? actuel = _lectures[cle];
    if (actuel != null && _memesNumeros(actuel, numeros)) return;
    if (actuel != null && numeros.length < actuel.length) return;
    _lectures[cle] = numeros.take(8).toList();
    await _sauverLectures();
  }

  bool _memesNumeros(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> enregistrerSollicitation(String reference, String site) async {
    if (reference.isEmpty) return;
    final String cle = '${dateDuJour()}|$reference|$site';
    if (_sollicites.contains(cle)) return;
    _sollicites.add(cle);
    _couches[site] = (_couches[site] ?? 0) + 1;
    await _sauver();
    notifyListeners();
  }

  // Connexion : 1 point par site et par compétition, quelle que soit la période.
  // Pas de second point : une seule attribution par compétition.
  Future<void> enregistrerConnexion(String reference, String site,
      int nombreNumeros, String periode) async {
    if (reference.isEmpty || nombreNumeros < _minimumConnexion) return;
    final String cleConnexion = '${dateDuJour()}|$reference|$site|connexion';
    if (_connexionsFaites.contains(cleConnexion)) return;
    _connexionsFaites.add(cleConnexion);
    _connexions[site] = (_connexions[site] ?? 0) + 1;
    await _sauver();
    notifyListeners();
  }

  Future<void> compterArrivees(InfosJour infos) async {
    if (!_charge) return;
    final String jour = dateDuJour();
    bool change = false;
    for (final InfoCourse? c in [infos.course1, infos.course2]) {
      if (c == null || !c.terminee || c.reference.isEmpty) continue;
      final String ref = '$jour|${c.reference}';
      if (_comptees.contains(ref)) continue;
      final List<int> arrivee6 = c.arrivee.take(6).toList();
      final String prefixe = '$ref|';
      final List<String> cles =
          _pronos.keys.where((k) => k.startsWith(prefixe)).toList();
      // Nouveau tiercé : une case par course pour chaque site (vide si pas de pronostic)
      for (final String site in _sitesVus) {
        final List<int>? prono = _pronos['$ref|$site'];
        final List<int> liste = _cases.putIfAbsent(site, () => <int>[]);
        while (liste.length < _nbCourses) {
          liste.add(_caseVide);
        }
        liste.add(prono == null ? _caseVide : _pointsTierce(prono, c.arrivee));
        // Taux par rang : chaque rang (1er à 6e) du pronostic du site est compté
        if (prono != null) {
          for (int k = 0; k < prono.length && k < 6; k++) {
            final List<int> stat =
                _statsRangs.putIfAbsent('$site|$k', () => <int>[0, 0]);
            stat[0]++;
            if (c.arrivee.take(3).contains(prono[k])) stat[1]++;
          }
        }
      }
      for (final String cle in cles) {
        final String site = cle.substring(prefixe.length);
        final int gagnes = _pointsPour(_pronos[cle]!, arrivee6);
        _points[site] = (_points[site] ?? 0) + gagnes;
        _pronos.remove(cle);
      }
      _lectures.removeWhere((k, _) => k.startsWith(prefixe));
      _comptees.add(ref);
      _nbCourses++;
      if (_premierCycle) {
        _nbAmorce++;
        _selectionner();
        if (_nbAmorce >= _coursesAmorcage) _premierCycle = false;
      }
      _pronos.removeWhere((k, _) => !k.startsWith('$jour|'));
      _tierceRetenus = _calculerTierce();
      if (_nbCourses >= _coursesCycle) _clore();
      change = true;
    }
    if (change) {
      await _sauver();
      await _sauverLectures();
      notifyListeners();
    }
  }
      // Zone 1 = 1re à 3e de l'arrivée, zone 2 = 4e à 6e.
  // Un numéro seul vaut 0. Zone 1 : 3 points par numéro si 2 numéros ou plus de zone 1,
  // sinon 2 points si validé par la zone 2. Zone 2 : le premier numéro valide,
  // les suivants comptent 1 point ; un numéro de zone 2 seul compte 1 point
  // s'il accompagne au moins 2 numéros de zone 1.
  static int _pointsPour(List<int> prono, List<int> arrivee6) {
    final List<int> zone1 = [];
    final List<int> zone2 = [];
    for (final int n in prono) {
      final int rang = arrivee6.indexOf(n);
      if (rang < 0) continue;
      if (rang < 3) {
        zone1.add(n);
      } else {
        zone2.add(n);
      }
    }
    int total = 0;
    if (zone1.length >= 2) {
      total += 3 * zone1.length;
    } else if (zone1.length == 1 && zone2.isNotEmpty) {
      total += 2;
    }
    if (zone2.length >= 2) {
      total += zone2.length - 1;
    } else if (zone2.length == 1 && zone1.length >= 2) {
      total += 1;
    }
    return total;
  }

  // Nouveau tiercé : 1 point par numéro du pronostic qui figure dans les 3 premiers
  // de l'arrivée (0, 1, 2 ou 3). Cette règle ne sert qu'au tiercé.
  static int _pointsTierce(List<int> prono, List<int> arrivee) {
    final List<int> top3 = arrivee.take(3).toList();
    int total = 0;
    for (final int n in prono) {
      if (top3.contains(n)) total++;
    }
    return total;
  }

  // Nouveau tiercé : les 3 sites qui ont le plus de points sur leurs cases.
  // En cas d'égalité, le site déjà retenu reste en place.
  List<String> _calculerTierce() {
    final List<String> vus = _sitesVus.toList();
    final Map<String, int> ordre = {
      for (int i = 0; i < vus.length; i++) vus[i]: i,
    };
    final List<String> ancien = _tierceRetenus;
    int rangAncien(String s) {
      final int i = ancien.indexOf(s);
      return i < 0 ? 999 : i;
    }

    vus.sort((a, b) {
      final int parTotal = totalCases(b).compareTo(totalCases(a));
      if (parTotal != 0) return parTotal;
      final int parAncien = rangAncien(a).compareTo(rangAncien(b));
      if (parAncien != 0) return parAncien;
      return ordre[a]!.compareTo(ordre[b]!);
    });
    return vus.take(_nombreTierce).toList();
  }

  void _selectionner() {
    final List<String> vus = _sitesVus.toList();
    if (vus.length <= _nombreRetenus) {
      _retenus = vus;
      return;
    }
    final Map<String, int> ordre = {
      for (int i = 0; i < vus.length; i++) vus[i]: i,
    };
    vus.sort((a, b) {
      final int parPoints = (_points[b] ?? 0).compareTo(_points[a] ?? 0);
      if (parPoints != 0) return parPoints;
      return ordre[a]!.compareTo(ordre[b]!);
    });
    _retenus = vus.take(_nombreRetenus).toList();
  }

  // Renouvellement : points, couches et sollicitations repartent à zéro.
  // Un site qui a répondu au moins une fois pendant la période précédente
  // repart à 1 ; les autres repartent à 0.
  void _clore() {
    _premierCycle = false;
    _selectionner();
    final List<String> repondus = _connexions.entries
        .where((e) => e.value > 0)
        .map((e) => e.key)
        .toList();
    _points.clear();
    _connexions
      ..clear()
      ..addAll({for (final String s in repondus) s: 1});
    _connexionsFaites.clear();
    _couches.clear();
    _sollicites.clear();
    _nbCourses = 0;
    _nbAmorce = 0;
    // Nouveau tiercé : les cases repartent à zéro ; les 3 sites retenus restent en place
    _cases.clear();
  }

  // Nouveau tiercé : cases d'un site, une par course, de la plus ancienne à la plus récente
  List<int> casesDe(String site) =>
      List<int>.unmodifiable(_cases[site] ?? const <int>[]);

  // Nouveau tiercé : total des cases d'un site (les cases vides ne comptent pas)
  int totalCases(String site) =>
      (_cases[site] ?? const <int>[]).fold<int>(0, (a, b) => b < 0 ? a : a + b);

  // Nombre de courses déjà comptées dans le cycle en cours
  int get nombreCourses => _nbCourses;

  // Nouveau tiercé : les 3 sites retenus
  List<String> get tierceRetenus => List<String>.unmodifiable(_tierceRetenus);

  // Nouveau tiercé : tous les sites qui ont pronostiqué pour la course. Chaque numéro
  // compte selon le taux de réussite de son couple « site + rang » (part de fois où ce rang
  // finit dans le top 3). Les 3 numéros les plus efficaces, sans doublon, sont retenus.
  List<int> numerosTierceRang(String reference) {
    final List<String> ordre = _classementSites();
    final List<_CandidatTierce> candidats = [];
    for (int si = 0; si < ordre.length; si++) {
      final List<int>? prono = pronoDu(reference, ordre[si]);
      if (prono == null) continue;
      for (int k = 0; k < prono.length && k < 6; k++) {
        candidats.add(_CandidatTierce(
          score: _taux(ordre[si], k),
          rang: k,
          siteIdx: si,
          numero: prono[k],
        ));
      }
    }
    candidats.sort((a, b) {
      final int parScore = b.score.compareTo(a.score);
      if (parScore != 0) return parScore;
      final int parRang = a.rang.compareTo(b.rang);
      if (parRang != 0) return parRang;
      return a.siteIdx.compareTo(b.siteIdx);
    });
    final List<int> numeros = [];
    for (final _CandidatTierce c in candidats) {
      if (numeros.length >= _nombreTierce) break;
      if (!numeros.contains(c.numero)) numeros.add(c.numero);
    }
    return numeros;
  }

  // Nouveau tiercé : sur les 3 sites retenus (remplacés par le site suivant du classement
  // s'ils n'ont pas de pronostic), on prend les 3 premiers numéros de chaque pronostic.
  // Le numéro le plus cité passe en tête ; en cas d'égalité, le site le mieux classé
  // départage, puis l'ordre d'apparition dans le pronostic.
  List<int> numerosTierce(String reference) {
    final List<String> ordre = [..._tierceRetenus, ..._classementRestant()];
    final List<String> donnent = [];
    for (final String site in ordre) {
      if (donnent.length >= _nombreTierce) break;
      final List<int>? prono = pronoDu(reference, site);
      if (prono == null || prono.isEmpty) continue;
      donnent.add(site);
    }
    // Pour chaque numéro : [nombre de citations, meilleur rang de site, position dans le pronostic]
    final Map<int, List<int>> stats = {};
    for (int rang = 0; rang < donnent.length; rang++) {
      final List<int> prono = pronoDu(reference, donnent[rang])!;
      final int limite = prono.length < 3 ? prono.length : 3;
      for (int pos = 0; pos < limite; pos++) {
        final int n = prono[pos];
        final List<int>? s = stats[n];
        if (s == null) {
          stats[n] = [1, rang, pos];
        } else {
          s[0]++;
        }
      }
    }
    final List<int> numeros = stats.keys.toList();
    numeros.sort((a, b) {
      final List<int> sa = stats[a]!;
      final List<int> sb = stats[b]!;
      if (sa[0] != sb[0]) return sb[0].compareTo(sa[0]);
      if (sa[1] != sb[1]) return sa[1].compareTo(sb[1]);
      return sa[2].compareTo(sb[2]);
    });
    return numeros.take(_nombreTierce).toList();
  }

  // Sites hors Trio, du meilleur au moins bon (même critère de total de cases)
  List<String> _classementRestant() {
    final List<String> reste =
        _sitesVus.where((s) => !_tierceRetenus.contains(s)).toList();
    final Map<String, int> ordre = {
      for (int i = 0; i < reste.length; i++) reste[i]: i,
    };
    reste.sort((a, b) {
      final int parTotal = totalCases(b).compareTo(totalCases(a));
      if (parTotal != 0) return parTotal;
      return ordre[a]!.compareTo(ordre[b]!);
    });
    return reste;
  }

  // Taux de réussite lissé d'un couple « site + rang » : (réussites + 1) / (citations + 2)
  double _taux(String site, int rang) {
    final List<int>? stat = _statsRangs['$site|$rang'];
    final int citations = stat == null ? 0 : stat[0];
    final int reussites = stat == null ? 0 : stat[1];
    return (reussites + 1) / (citations + 2);
  }

  // Tous les sites, du plus fort au moins fort (total de cases, puis ordre d'arrivée)
  List<String> _classementSites() {
    final List<String> vus = _sitesVus.toList();
    final Map<String, int> ordre = {
      for (int i = 0; i < vus.length; i++) vus[i]: i,
    };
    vus.sort((a, b) {
      final int parTotal = totalCases(b).compareTo(totalCases(a));
      if (parTotal != 0) return parTotal;
      return ordre[a]!.compareTo(ordre[b]!);
    });
    return vus;
  }

  Future<void> _sauver() async {
    if (!_charge) return;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cle,
        jsonEncode({
          'points': _points,
          'connexions': _connexions,
          'connexionsFaites': _connexionsFaites.toList(),
          'couches': _couches,
          'sollicites': _sollicites.toList(),
          'pronos': _pronos,
          'comptees': _comptees.toList(),
          'sitesVus': _sitesVus.toList(),
          'nbCourses': _nbCourses,
          'nbAmorce': _nbAmorce,
          'retenus': _retenus,
          'premierCycle': _premierCycle,
          'cases': _cases,
          'tierceRetenus': _tierceRetenus,
          'casesRemisesV2': _casesRemisesV2,
          'statsRangs': _statsRangs,
        }),
      );
    } catch (_) {}
  }

  Future<void> _sauverLectures() async {
    if (!_charge) return;
    try {
      final String jour = dateDuJour();
      _lectures.removeWhere((k, _) => !k.startsWith('$jour|'));
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cleLectures,
        jsonEncode({'lectures': _lectures}),
      );
    } catch (_) {}
  }
}

class _CandidatTierce {
  _CandidatTierce({
    required this.score,
    required this.rang,
    required this.siteIdx,
    required this.numero,
  });

  final double score;
  final int rang;
  final int siteIdx;
  final int numero;
}
