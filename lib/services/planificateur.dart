import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'calendrier_lectures.dart';
import 'chargeur_page.dart';
import 'extracteur_cotes.dart';
import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';
import 'service_premier_plan.dart';
import 'suivi_sites.dart';

enum EtatEtape { attente, enCours, terminee, echec }

enum EtatDM { repos, travail, changement }

class CoteGrille20 {
  const CoteGrille20({
    required this.numero,
    this.ancienne,
    this.nouvelle,
  });

  final int numero;
  final double? ancienne;
  final double? nouvelle;

  CoteGrille20 mettreAJour(double val) {
    final double? prec = nouvelle ?? ancienne;
    return CoteGrille20(
      numero: numero,
      ancienne: prec,
      nouvelle: val,
    );
  }
}

class Planificateur extends ChangeNotifier {
  Planificateur(this.lecteur, this.suivi) {
    suivi.surLecture = _surSiteLu;
  }

  final LecteurSite lecteur;
  final SuiviSites suivi;

  InfosJour? infos;
  bool enCours = false;
  bool lectureLonaci = false;
  String message = '';

  final Map<String, List<List<int>>> _lignes = {};
  final Set<String> _dmTraitees = {};
  String _refSynthese = '';
  List<int> _dernierClassement = const [];

  final Map<int, CoteGrille20> _cotesZone4 = {};
  String _jourCotesActif = '';
  String _refCotesZone4 = '';
  String _urlCotesZone4 = '';
  String _diagCotes = 'pas encore tentée';

  String _periodeCharlesFerrero = '';
  String _statutCharlesFerrero = 'en attente';
  List<int> _selectionCharlesFerrero = const [];

  List<int> _toca = const [];
  bool _tocaFigee = false;

  InfoCourse? _suivie;
  int _tentatives = 0;
  final Set<String> _archivees = {};
  final Set<String> _sansArrivee = {};
  final Set<String> _periodesFaites = {};
  final Set<String> _prechauffagesPeriodesFaits = {};

  Future<bool> _fileHistorique = Future<bool>.value(true);

  bool _dmTravail = false;
  bool _sitesEnCours = false;
  DateTime? _dmChangementJusquA;
  Timer? _minuteurChangementDM;

  final Map<int, EtatEtape> _etapes = {
    1: EtatEtape.attente,
    2: EtatEtape.attente,
    3: EtatEtape.attente,
    4: EtatEtape.attente,
  };
  final Map<int, String> _detail = {
    1: 'Pas encore lue',
    2: 'Pas encore lus',
    3: 'Pas encore faite',
    4: 'Aucune information pour le moment',
  };

  Timer? _minuteurLectures;
  Timer? _minuteurArrivee;
  Timer? _minuteurDepart;
  Timer? _minuteurPeriode;
  Timer? _minuteurDM;
  Timer? _minuteurTardif;
  bool _arrete = false;
  String _jour = '';
  bool _charge = false;

  static const String _cleStockage = 'planificateur_v1';
  static const String _cleHistorique = 'historique_v1';
  static const int _joursHistorique = 60;

  static const Map<String, int> _fenetresSynthese = {
    '45': 45,
    'H1': 60,
    'H2': 120,
  };

  static const List<int> _minutesDM = [30, 15];

  static const Map<int, int> _avanceDMParMinute = {30: 10, 15: 0};
  static const Map<int, int> _graceDMParMinute = {30: 5, 15: 7};

  static const List<int> _decalagesArrivee = [10, 15, 20];

  static const Set<String> _sitesTardifs = {'Equidia'};
  static const int _tardifDebutMin = 20;
  static const int _tardifFinMin = 5;
  static const Duration _tardifIntervalle = Duration(minutes: 2);

  static const int _avanceRecherche = 16;
  static const int _graceRecherche = 10;

  List<List<int>> ligne(String cle) {
    if (cle == 'TOCA') return _toca.isEmpty ? const [] : [_toca];
    return _lignes[cle] ?? const [];
  }

  CoteGrille20 coteCheval(int numero) {
    return _cotesZone4[numero] ?? CoteGrille20(numero: numero);
  }

  List<int> get selectionCharlesFerrero => _selectionCharlesFerrero;

  String get statutCharlesFerrero => _statutCharlesFerrero;

  EtatEtape etape(int n) => _etapes[n] ?? EtatEtape.attente;

  EtatDM get etatDM {
    if (_dmTravail) return EtatDM.travail;
    final DateTime? fin = _dmChangementJusquA;
    if (fin != null && DateTime.now().isBefore(fin)) {
      return EtatDM.changement;
    }
    return EtatDM.repos;
  }

  int get numeroVigueur {
    final InfosJour? i = infos;
    return i == null ? 1 : numeroCourseVigueur(i);
  }

  String resumeEtapes() {
    const Map<int, String> noms = {
      1: 'LONACI',
      2: 'Sites',
      3: 'Synthèse',
      4: 'Dernière minute',
    };
    final String lignes = noms.entries
        .map((e) => '${e.key} ${e.value} : ${_detail[e.key] ?? ''}')
        .join('\n');
    return '$lignes\nCotes : $_diagCotes\nCharles Ferrero ($_periodeCharlesFerrero) : $_statutCharlesFerrero';
  }

  void _etape(int n, EtatEtape e, String texte) {
    _etapes[n] = e;
    _detail[n] = texte;
  }

  bool get actualise => lectureLonaci || _sitesEnCours;

  Future<void> demarrer() async {
    await _charger();
    ServicePremierPlan.demarrer();
    _cycle();
  }

  Future<void> forcer() => _cycle(manuel: true);

  Future<void> relancerSites() => _cycle(avecLonaci: false, manuel: true);

  void _surSiteLu() {
    if (_arrete) return;
    _prevenir();
  }

  String _cleCourseDuJour(InfoCourse course) {
    final String jour = dateDuJour();
    final String ref = normaliser(course.reference).replaceAll(' ', '');
    final String nom = normaliser(course.nom);
    final String heure = normaliser(course.heure);
    final String detail = [ref, nom, heure].where((s) => s.isNotEmpty).join('_');
    return '$jour|${detail.isEmpty ? 'course_active' : detail}';
  }

  void _verifierChangementJourEtCourse(InfoCourse? course) {
    final String jourActuel = dateDuJour();
    if (_jourCotesActif != jourActuel) {
      _jourCotesActif = jourActuel;
      _refCotesZone4 = '';
      _urlCotesZone4 = '';
      _cotesZone4.clear();
      _periodesFaites.clear();
      _prechauffagesPeriodesFaits.clear();
      _selectionCharlesFerrero = const [];
      _statutCharlesFerrero = 'nouveau jour';
    }

    if (course == null) {
      _refCotesZone4 = '';
      _urlCotesZone4 = '';
      _cotesZone4.clear();
      _selectionCharlesFerrero = const [];
      _statutCharlesFerrero = 'en attente';
      return;
    }

    final String cle = _cleCourseDuJour(course);
    if (_refCotesZone4 != cle) {
      _refCotesZone4 = cle;
      _urlCotesZone4 = '';
      _cotesZone4.clear();
      _periodesFaites.removeWhere((k) => !k.startsWith('$jourActuel|${course.reference}|'));
      _prechauffagesPeriodesFaits
          .removeWhere((k) => !k.startsWith('$jourActuel|${course.reference}|'));
      _selectionCharlesFerrero = const [];
      _statutCharlesFerrero = 'nouvelle course';
    }
  }

  Future<void> _mettreAJourCharlesFerrero(
    InfoCourse course, {
    required String periode,
  }) async {
    _periodeCharlesFerrero = periode;
    final Set<int> exclus = course.nonPartants.toSet();
    final List<MapEntry<int, CoteGrille20>> tries = _cotesZone4.entries
        .where((e) => !exclus.contains(e.key) && e.value.nouvelle != null)
        .toList()
      ..sort((a, b) => a.value.nouvelle!.compareTo(b.value.nouvelle!));

    if (tries.isNotEmpty) {
      _selectionCharlesFerrero = tries.take(6).map((e) => e.key).toList();
      _statutCharlesFerrero =
          '$periode · ${_selectionCharlesFerrero.join('-')} (${_heureCourte()})';
    } else {
      _statutCharlesFerrero = '$periode · suivi actif (${_heureCourte()})';
    }
  }

  Future<void> _executerPeriodeActualisation(
    InfoCourse? course, {
    required String periode,
  }) async {
    _verifierChangementJourEtCourse(course);
    if (course == null) {
      _prevenir();
      return;
    }

    final Map<int, double>? lues = await _lireCotesGenybet(course);
    if (lues != null && lues.isNotEmpty) {
      final Set<int> exclus = course.nonPartants.toSet();
      for (final MapEntry<int, double> entry in lues.entries) {
        final int numCheval = entry.key;
        if (numCheval < 1 || numCheval > 20 || exclus.contains(numCheval)) {
          continue;
        }
        final CoteGrille20 existante =
            _cotesZone4[numCheval] ?? CoteGrille20(numero: numCheval);
        _cotesZone4[numCheval] = existante.mettreAJour(entry.value);
      }
    }

    await _mettreAJourCharlesFerrero(course, periode: periode);
    _prevenir();
  }

  Future<void> _charger() async {
    if (_charge) return;
    _charge = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? brut = prefs.getString(_cleStockage);
      if (brut == null) return;
      final Map<String, dynamic> m = jsonDecode(brut) as Map<String, dynamic>;
      if (m['jour'] != dateDuJour()) return;
      _jour = dateDuJour();
      _jourCotesActif = _jour;
      _refSynthese = m['ref'] as String? ?? '';
      _refCotesZone4 = m['refCotes'] as String? ?? '';
      _urlCotesZone4 = m['urlCotes'] as String? ?? '';
      _selectionCharlesFerrero =
          List<int>.from(m['charlesFerrero'] as List? ?? const []);
      _cotesZone4.clear();
      final dynamic rawCotes = m['cotesZone4'];
      if (rawCotes is Map) {
        rawCotes.forEach((k, v) {
          final int? numCheval = int.tryParse(k.toString());
          if (numCheval != null && v is Map) {
            _cotesZone4[numCheval] = CoteGrille20(
              numero: numCheval,
              ancienne: (v['ancienne'] as num?)?.toDouble(),
              nouvelle: (v['nouvelle'] as num?)?.toDouble(),
            );
          }
        });
      }
      _lignes
        ..clear()
        ..addAll((m['lignes'] as Map<String, dynamic>).map((k, v) => MapEntry(
            k,
            (v as List)
                .map((g) => List<int>.from(g as List))
                .toList())));
      _dmTraitees
        ..clear()
        ..addAll(List<String>.from(m['dmTraitees'] as List? ?? const []));
      _periodesFaites
        ..clear()
        ..addAll(List<String>.from(m['periodesFaites'] as List? ?? const []));
      _dernierClassement =
          List<int>.from(m['dernierClassement'] as List? ?? const []);
      _toca = List<int>.from(m['toca'] as List? ?? const []);
      _tocaFigee = m['tocaFigee'] as bool? ?? false;
      final dynamic s = m['suivie'];
      _suivie =
          s == null ? null : _depuisJson(Map<String, dynamic>.from(s as Map));
      _tentatives = m['tentatives'] as int? ?? 0;
      _archivees
        ..clear()
        ..addAll(List<String>.from(m['archivees'] as List? ?? const []));
      _sansArrivee
        ..clear()
        ..addAll(List<String>.from(m['sansArrivee'] as List? ?? const []));
    } catch (_) {}
  }

  Future<void> _sauver() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cleStockage,
        jsonEncode({
          'jour': dateDuJour(),
          'ref': _refSynthese,
          'refCotes': _refCotesZone4,
          'urlCotes': _urlCotesZone4,
          'charlesFerrero': _selectionCharlesFerrero,
          'cotesZone4': _cotesZone4.map((k, v) => MapEntry('$k', {
                'ancienne': v.ancienne,
                'nouvelle': v.nouvelle,
              })),
          'lignes': _lignes,
          'dmTraitees': _dmTraitees.toList(),
          'periodesFaites': _periodesFaites.toList(),
          'dernierClassement': _dernierClassement,
          'toca': _toca,
          'tocaFigee': _tocaFigee,
          'suivie': _suivie == null ? null : _versJson(_suivie!),
          'tentatives': _tentatives,
          'archivees': _archivees.toList(),
          'sansArrivee': _sansArrivee.toList(),
        }),
      );
    } catch (_) {}
  }

  static String _jourIso([DateTime? d]) {
    final DateTime n = d ?? DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }

  String _cle(InfoCourse c) => '${dateDuJour()}|${c.reference}';

  String _clePeriode(InfoCourse c, String cle) =>
      '${dateDuJour()}|${c.reference}|$cle';

  int _avanceDMde(int m) => _avanceDMParMinute[m] ?? 10;

  int _graceDMde(int m) => _graceDMParMinute[m] ?? 5;

  int _minutesDe(String heure) {
    final RegExpMatch? m = RegExp(r'(\d{1,2})h(\d{2})').firstMatch(heure);
    if (m == null) return 9999;
    return int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
  }

  InfoCourse? _trouver(InfosJour i, String ref) {
    if (ref.isEmpty) return null;
    for (final InfoCourse? c in [i.course1, i.course2]) {
      if (c != null && c.reference == ref) return c;
    }
    return null;
  }

  void _appliquerLecture(InfosJour lu) {
    final InfoCourse? s = _suivie;
    if (s == null) {
      final InfosJour? ancien = infos;
      infos = ancien == null ? lu : ancien.fusionner(lu);
      return;
    }
    final InfoCourse? vu = _trouver(lu, s.reference);
    final InfoCourse courante = vu == null ? s : s.fusionner(vu);
    InfoCourse? autre;
    for (final InfoCourse? c in [lu.course1, lu.course2]) {
      if (c != null && c.reference != s.reference) {
        autre = c;
        break;
      }
    }
    _suivie = courante;
    final List<InfoCourse> paire = [courante, if (autre != null) autre];
    paire.sort((a, b) => _minutesDe(a.heure).compareTo(_minutesDe(b.heure)));
    infos = InfosJour(
      course1: paire[0],
      course2: paire.length > 1 ? paire[1] : null,
    );
  }

  String _heureCourte() {
    final DateTime n = DateTime.now();
    return '${n.hour}h${n.minute.toString().padLeft(2, '0')}';
  }

  Future<String?> _chargerHtml(String url) async {
    try {
      return await telecharger(url);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _resoudreUrlCotesGenybet(InfoCourse course) async {
    _verifierChangementJourEtCourse(course);
    if (_urlCotesZone4.isNotEmpty) return _urlCotesZone4;

    final DateTime now = DateTime.now();
    final String d = '${now.day.toString().padLeft(2, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-${now.year}';
    final String? programme =
        await _chargerHtml('https://www.genybet.fr/reunions/$d');
    if (programme == null || programme.isEmpty) {
      _diagCotes = 'programme indisponible';
      return null;
    }

    final String cibleNom = normaliser(course.nom);
    final String cibleRef = normaliser(course.reference).replaceAll(' ', '');
    final RegExp lien = RegExp(
      r'<a[^>]*href="([^"]*courses/[^"]+)"[^>]*>(.*?)</a>',
      caseSensitive: false,
      dotAll: true,
    );

    String? premierLien;
    for (final RegExpMatch m in lien.allMatches(programme)) {
      final String href = m.group(1)!;
      final String url = href.startsWith('http')
          ? href
          : 'https://www.genybet.fr${href.startsWith('/') ? '' : '/'}$href';
      premierLien ??= url;

      final String libelle = normaliser(sansBalises(m.group(2)!));
      final String hrefNorm = normaliser(href).replaceAll(' ', '');
      if ((cibleNom.isNotEmpty &&
              (libelle.contains(cibleNom) || cibleNom.contains(libelle))) ||
          (cibleRef.isNotEmpty &&
              (libelle.replaceAll(' ', '').contains(cibleRef) ||
                  hrefNorm.contains(cibleRef)))) {
        _urlCotesZone4 = url;
        return url;
      }
    }

    if (premierLien != null) {
      _urlCotesZone4 = premierLien;
      return premierLien;
    }
    _diagCotes = 'aucun lien trouvé pour « ${course.nom} »';
    return null;
  }

  Future?> _lireCotesGenybet(InfoCourse course) async {
    try {
      final String? url = await _resoudreUrlCotesGenybet(course);
      if (url == null || url.isEmpty) return null;

      final String? page = await _chargerHtml(url);
      if (page == null || page.trim().isEmpty) {
        _diagCotes = 'page vide (${_heureCourte()})';
        return null;
      }

      final Map<int, double> res = {};
      for (final List<String> c in lignesTableau(page)) {
        if (c.isEmpty) continue;
        final int? numero = int.tryParse(c[0].trim());
        if (numero == null || numero < 1 || numero > 20) continue;
        if (normaliser(c.join(' ')).contains('non partant')) continue;

        for (int i = c.length - 1; i >= 1; i--) {
          final double? cote = lireNombre(c[i], exact: true) ??
              double.tryParse(c[i].trim().replaceAll(',', '.'));
          if (cote != null && cote >= 1.0) {
            res[numero] = cote;
            break;
          }
        }
      }
      _diagCotes = res.isEmpty
          ? 'page lue (${page.length} car.), 0 cote trouvée'
          : '${res.length} cotes lues à ${_heureCourte()}';
      return res;
    } catch (e) {
      _diagCotes = 'erreur : $e';
      return null;
    }
  }

  void _completerSansArrivee() {
    final InfosJour? i = infos;
    if (i == null || _sansArrivee.isEmpty) return;
    for (final InfoCourse? c in [i.course1, i.course2]) {
      if (c == null || !c.terminee) continue;
      final String cle = _cle(c);
      if (!_sansArrivee.contains(cle)) continue;
      _ecrireHistorique({'cle': cle, 'arrivee': c.arrivee}).then((ok) {
        if (ok) _sansArrivee.remove(cle);
      });
    }
  }

  Future<bool> _ecrireHistorique(Map<String, dynamic> e) {
    final Future<bool> suite =
        _fileHistorique.then((_) => _ecrireHistoriqueUne(e));
    _fileHistorique = suite;
    return suite;
  }

  Future<bool> _ecrireHistoriqueUne(Map<String, dynamic> e) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<dynamic> liste = jsonDecode(
              prefs.getString(_cleHistorique) ?? '[]') as List<dynamic>;

      final int i = liste.indexWhere((x) => (x as Map)['cle'] == e['cle']);
      if (i >= 0) {
        if ((e['arrivee'] as List).isNotEmpty) {
          (liste[i] as Map)['arrivee'] = e['arrivee'];
        }
        if (e.containsKey('lignes')) {
          (liste[i] as Map)['lignes'] = e['lignes'];
        }
      } else if (e.containsKey('jour')) {
        liste.add(e);
      }

      final DateTime limite =
          DateTime.now().subtract(const Duration(days: _joursHistorique));
      liste.removeWhere((x) {
        final DateTime? d =
            DateTime.tryParse(((x as Map)['jour'] as String?) ?? '');
        return d == null || d.isBefore(limite);
      });

      await prefs.setString(_cleHistorique, jsonEncode(liste));
      return true;
    } catch (err) {
      message = 'Historique non enregistré : $err';
      _prevenir();
      return false;
    }
  }

  Map<String, dynamic> _entree(InfoCourse c, {required bool avecArrivee}) => {
        'cle': _cle(c),
        'jour': _jourIso(),
        'heure': c.heure,
        'reference': c.reference,
        'arrivee': avecArrivee ? c.arrivee : <int>[],
        'lignes': {
          for (final String k in ['DM', '45', 'H1', 'H2'])
            k: _lignes[k] ?? const <List<int>>[],
          'TOCA': _tocaFigee && _toca.isNotEmpty
              ? [_toca]
              : const <List<int>>[],
        },
      };

  void _creerEntree(InfoCourse c) {
    _ecrireHistorique(_entree(c, avecArrivee: false));
  }

  void _creerEntreesCaptees(InfosJour lu) {
    for (final InfoCourse? c in [lu.course1, lu.course2]) {
      if (c == null || _archivees.contains(_cle(c))) continue;
      if (_suivie != null && c.reference == _suivie!.reference) continue;
      _ecrireHistorique({
        'cle': _cle(c),
        'jour': _jourIso(),
        'heure': c.heure,
        'reference': c.reference,
        'arrivee': <int>[],
      });
    }
  }

  void _majEntree() {
    final InfoCourse? s = _suivie;
    if (s == null) return;
    _ecrireHistorique(_entree(s, avecArrivee: false));
  }

  Future<bool> _archiver({required bool avecArrivee}) async {
    final InfoCourse? s = _suivie;
    if (s == null) return false;
    final String cle = _cle(s);
    final bool ecrit =
        await _ecrireHistorique(_entree(s, avecArrivee: avecArrivee));
    if (!ecrit) return false;

    _archivees.add(cle);
    if (!avecArrivee) _sansArrivee.add(cle);
    _suivie = null;
    _tentatives = 0;
    _minuteurArrivee?.cancel();
    _reinitialiser();
    return true;
  }

  bool _adopter() {
    final InfosJour? i = infos;
    if (i == null || _suivie != null) return false;
    for (final InfoCourse? c in [i.course1, i.course2]) {
      if (c == null || _archivees.contains(_cle(c))) continue;
      _suivie = c;
      _tentatives = 0;
      _creerEntree(c);
      return true;
    }
    return false;
  }

  Future<void> _verifierArchivage() async {
    for (int g = 0; g < 4; g++) {
      final InfoCourse? s = _suivie;
      if (s != null) {
        if (s.terminee) {
          if (!await _archiver(avecArrivee: true)) break;
        } else if (_tentatives >= _decalagesArrivee.length) {
          if (!await _archiver(avecArrivee: false)) break;
        } else {
          break;
        }
      } else if (!_adopter()) {
        break;
      }
    }
    _programmerArrivee();
  }

  void _programmerArrivee() {
    _minuteurArrivee?.cancel();
    final InfoCourse? s = _suivie;
    if (s == null || _arrete || _tentatives >= _decalagesArrivee.length) return;
    final DateTime maintenant = DateTime.now();
    final DateTime? d = CalendrierLectures.depart(s, maintenant);
    if (d == null) return;
    final DateTime quand =
        d.add(Duration(minutes: _decalagesArrivee[_tentatives]));
    Duration attente = quand.difference(maintenant);
    if (attente.isNegative) attente = Duration.zero;
    _minuteurArrivee = Timer(attente, _tentativeArrivee);
  }

  Future<void> _tentativeArrivee() async {
    if (_arrete) return;
    if (enCours) {
      _minuteurArrivee = Timer(const Duration(seconds: 30), _tentativeArrivee);
      return;
    }
    if (_suivie == null) return;

    enCours = true;
    lectureLonaci = true;
    _tentatives++;
    _prevenir();

    await _lireLonaci();
    lectureLonaci = false;

    enCours = false;
    _prevenir();
    _programmerArrivee();
    _programmerDepart();
    _programmerPeriodes();
    _programmerDM();
    _programmerTardifs();
    _sauver();
  }

  InfoCourse? _courseVigueur() {
    final InfosJour? i = infos;
    if (i == null) return null;
    final int n = numeroCourseVigueur(i);
    final InfoCourse? c = n == 1 ? i.course1 : i.course2;
    if (c == null || c.terminee) return null;
    return c;
  }

  Future<void> _cycle({bool avecLonaci = true, bool manuel = false}) async {
    if (enCours) return;
    enCours = true;
    message = avecLonaci ? 'Lecture en cours…' : 'Lecture des sites…';
    _prevenir();

    bool lonaciOk = true;
    if (avecLonaci) {
      lectureLonaci = true;
      _etape(1, EtatEtape.enCours, 'Lecture en cours…');
      _prevenir();
      lonaciOk = await _lireLonaci();
      lectureLonaci = false;
      final InfosJour? lu = infos;
      final bool trouvees =
          lu != null && (lu.course1 != null || lu.course2 != null);
      if (lonaciOk && trouvees) {
        _etape(1, EtatEtape.terminee, 'Courses trouvées');
      } else {
        _etape(1, EtatEtape.echec,
            lonaciOk ? 'Aucune course trouvée' : 'LONACI non lue');
      }
    }

    await _passageSites(forcer: manuel, periode: manuel ? 'MANUEL' : 'CYCLE');

    if (avecLonaci) {
      final DateTime suivante = _suivante(lonaciOk);
      _programmer(suivante);
      final String quand =
          '${suivante.hour}h${suivante.minute.toString().padLeft(2, '0')}';
      if (!lonaciOk) {
        message = 'Site non lu, nouvel essai à $quand';
      } else if (infos?.complet == true) {
        message = 'Courses trouvées, prochaine lecture à $quand';
      } else {
        message = 'Courses incomplètes, nouvel essai à $quand';
      }
    } else {
      message =
          'Sites relus : ${suivi.complets(numeroVigueur)} sur ${suivi.total} complets';
    }

    enCours = false;
    _prevenir();
    _programmerDepart();
    _programmerArrivee();
    _programmerPeriodes();
    _programmerDM();
    _programmerTardifs();
    _sauver();
  }

  Future<bool> _passageSites({
    bool forcer = false,
    String periode = 'CYCLE',
  }) async {
    final InfosJour? i = infos;
    final InfoCourse? active = _courseVigueur();
    _verifierChangementJourEtCourse(active);

    if (i == null || (i.course1 == null && i.course2 == null)) {
      await _mettreAJourCharlesFerrero(
        active ??
            const InfoCourse(
              reference: '',
              hippodrome: '',
              nom: '',
              heure: '',
              discipline: '',
              distance: '',
              partants: '',
            ),
        periode: periode,
      );
      return false;
    }

    if (!forcer) {
      if (active == null || !_fenetreOuverte(active, DateTime.now())) {
        await _executerPeriodeActualisation(active, periode: periode);
        return false;
      }
    }

    _sitesEnCours = true;
    _etape(2, EtatEtape.enCours, 'Lecture des sites…');
    _prevenir();
    try {
      await suivi.lancer(i);
      await _executerPeriodeActualisation(active, periode: periode);
    } finally {
      _sitesEnCours = false;
    }
    if (_arrete) return false;
    final int n = numeroCourseVigueur(i);
    final int complets = suivi.complets(n);
    _etape(
      2,
      complets > 0 ? EtatEtape.terminee : EtatEtape.echec,
      'Sites complets : $complets sur ${suivi.total}',
    );
    _majToca(n);
    _prevenir();
    _sauver();
    return true;
  }

  Future<bool> _lireLonaci() async {
    final String jour = dateDuJour();
    if (jour != _jour) {
      _jour = jour;
      infos = null;
      _suivie = null;
      _tentatives = 0;
      _archivees.clear();
      _sansArrivee.clear();
      _cotesZone4.clear();
      _jourCotesActif = jour;
      _refCotesZone4 = '';
      _urlCotesZone4 = '';
      _selectionCharlesFerrero = const [];
      _minuteurArrivee?.cancel();
      _reinitialiser();
      _refSynthese = '';
    }
    try {
      final InfosJour lu = await lecteur.lire();
      _appliquerLecture(lu);
      _creerEntreesCaptees(lu);
      _completerSansArrivee();
      await _verifierArchivage();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _verifierCourse(InfoCourse c) {
    if (_refSynthese.isNotEmpty && _refSynthese != c.reference) {
      _reinitialiser();
    }
    _refSynthese = c.reference;
  }

  void _reinitialiser() {
    _lignes.clear();
    _dmTraitees.clear();
    _periodesFaites.clear();
    _prechauffagesPeriodesFaits.clear();
    _dmChangementJusquA = null;
    _dernierClassement = const [];
    _toca = const [];
    _tocaFigee = false;
    _sauver();
  }

  bool _periodeAtteinte(InfoCourse c, String cle, DateTime maintenant) {
    final int? minutes = _fenetresSynthese[cle];
    final DateTime? depart = CalendrierLectures.depart(c, maintenant);
    if (minutes == null || depart == null) return false;
    final DateTime cible = depart.subtract(Duration(minutes: minutes));
    return !maintenant.isBefore(cible);
  }

  void _programmerPeriodes() {
    _minuteurPeriode?.cancel();
    final InfoCourse? c = _courseVigueur();
    if (c == null || _arrete) return;
    final DateTime maintenant = DateTime.now();
    final DateTime? d = CalendrierLectures.depart(c, maintenant);
    if (d == null) return;

    DateTime? quand;
    String? cle;
    for (final MapEntry<String, int> p in _fenetresSynthese.entries) {
      final String clePeriode = _clePeriode(c, p.key);
      if (_periodesFaites.contains(clePeriode)) continue;

      final DateTime cible = d.subtract(Duration(minutes: p.value));
      final DateTime lancement =
          cible.subtract(const Duration(minutes: _avanceRecherche));
      final DateTime fin = cible.add(const Duration(minutes: _graceRecherche));
      if (!maintenant.isBefore(fin)) continue;

      final bool dejaPrechauffe =
          _prechauffagesPeriodesFaits.contains(clePeriode);
      final DateTime evenement = (!dejaPrechauffe && lancement.isAfter(maintenant))
          ? lancement
          : (cible.isAfter(maintenant) ? cible : maintenant);

      if (quand == null || evenement.isBefore(quand)) {
        quand = evenement;
        cle = p.key;
      }
    }
    if (quand == null || cle == null) return;

    final String cleFinale = cle;
    _minuteurPeriode = Timer(quand.difference(maintenant), () {
      if (_arrete) return;
      if (enCours) {
        _minuteurPeriode =
            Timer(const Duration(minutes: 1), _programmerPeriodes);
        return;
      }
      _passagePeriode(cleFinale);
    });
  }

  Future<void> _passagePeriode(String cle) async {
    if (_arrete) return;
    final InfoCourse? cv = _courseVigueur();
    enCours = true;
    _prevenir();
    try {
      final DateTime maintenant = DateTime.now();
      final bool heureExacte =
          cv != null && _periodeAtteinte(cv, cle, maintenant);

      if (cv != null && !heureExacte) {
        _prechauffagesPeriodesFaits.add(_clePeriode(cv, cle));
      }

      final bool lu =
          await _passageSites(forcer: true, periode: heureExacte ? cle : '$cle-PRE');

      if (lu && heureExacte && cv != null) {
        _ecrirePeriode(cle);
        _periodesFaites.add(_clePeriode(cv, cle));
      } else if (cv != null && heureExacte) {
        await _executerPeriodeActualisation(cv, periode: cle);
        _etape(3, EtatEtape.echec, 'Rafraîchissement impossible pour $cle');
      }
    } finally {
      enCours = false;
      _prevenir();
      _programmerPeriodes();
      _programmerDM();
      _programmerTardifs();
      _sauver();
    }
  }

  void _ecrirePeriode(String cle) {
    final InfoCourse? c = _courseVigueur();
    final InfosJour? i = infos;
    if (c == null || i == null) return;
    final int n = numeroCourseVigueur(i);
    if (suivi.complets(n) < 1) {
      _etape(3, EtatEtape.echec, 'Synthèse impossible : aucun site complet');
      return;
    }
    final List<int> cl = _classement(n);
    if (cl.isEmpty) return;
    _dernierClassement = cl;
    _lignes[cle] = cle == 'H1' ? _basesH1(cl) : _sixChevaux(cl);
    if (cle == 'H1') {
      _majToca(n);
      _tocaFigee = _toca.isNotEmpty;
    }
    _etape(3, EtatEtape.terminee,
        'Synthèse sur ${suivi.complets(n)} sites · ${c.reference}');
    _majEntree();
    _sauver();
  }

  Set<int> _exclus(int n) {
    final InfosJour? i = infos;
    if (i == null) return {};
    final InfoCourse? c = n == 1 ? i.course1 : i.course2;
    return c == null ? {} : c.nonPartants.toSet();
  }

  List<int> _classement(int n) {
    final Set<int> exclus = _exclus(n);
    return suivi.classement(n).where((k) => !exclus.contains(k)).toList();
  }

  void _majToca(int n) {
    if (_tocaFigee || suivi.complets(n) < 1) return;
    final Set<int> retenus = _classement(n).take(6).toSet();
    for (final String k in ['DM', '45', 'H1', 'H2']) {
      for (final List<int> g in _lignes[k] ?? const <List<int>>[]) {
        retenus.addAll(g);
      }
    }
    final Map<int, int> comptes = suivi.comptes(n);
    final List<int> candidats = comptes.keys
        .where((k) => !retenus.contains(k))
        .toList()
      ..sort((a, b) {
        final int parCompte = comptes[b]!.compareTo(comptes[a]!);
        if (parCompte != 0) return parCompte;
        return a.compareTo(b);
      });
    _toca = candidats.take(6).toList();
  }

  List<List<int>> _bases(List<int> cl) => [
        cl.take(1).toList(),
        cl.take(2).toList(),
        cl.take(3).toList(),
      ];

  List<List<int>> _sixChevaux(List<int> cl) => [
        cl.take(3).toList(),
        cl.skip(3).take(3).toList(),
      ];

  List<List<int>> _basesH1(List<int> cl) => [
        cl.take(1).toList(),
        cl.skip(1).take(2).toList(),
        cl.skip(3).take(3).toList(),
      ];

  void _programmerDM() {
    _minuteurDM?.cancel();
    final InfosJour? i = infos;
    if (i == null || _arrete) return;
    final int n = numeroCourseVigueur(i);
    final InfoCourse? c = n == 1 ? i.course1 : i.course2;
    if (c == null || c.terminee) return;
    _verifierCourse(c);

    final DateTime maintenant = DateTime.now();
    final DateTime? d = CalendrierLectures.depart(c, maintenant);
    if (d == null) return;

    final List<int> aVenir = _minutesDM
        .where((m) => !_dmTraitees.contains('$m'))
        .where((m) => d.subtract(Duration(minutes: m)).isAfter(maintenant))
        .toList()
      ..sort((a, b) => b.compareTo(a));
    for (final int m in _minutesDM) {
      if (!_dmTraitees.contains('$m') &&
          !d.subtract(Duration(minutes: m)).isAfter(maintenant)) {
        _dmTraitees.add('$m');
      }
    }
    if (aVenir.isEmpty) return;

    final int m = aVenir.first;
    final DateTime moment = d.subtract(Duration(minutes: m));
    final DateTime lancement =
        moment.subtract(Duration(minutes: _avanceDMde(m)));
    final DateTime debut =
        lancement.isAfter(maintenant) ? lancement : maintenant;

    _minuteurDM = Timer(debut.difference(maintenant), () {
      _passageDM(m);
    });
  }

  Future<void> _passageDM(int m) async {
    if (_arrete) return;
    if (enCours) {
      _minuteurDM = Timer(const Duration(minutes: 1), () => _passageDM(m));
      return;
    }
    final InfoCourse? c = _courseVigueur();
    final InfosJour? i = infos;
    if (c == null || i == null) return;
    final int n = numeroCourseVigueur(i);

    enCours = true;
    _dmTravail = true;
    _prevenir();

    await _passageSites(periode: 'DM-$m');

    final DateTime? d = CalendrierLectures.depart(c, DateTime.now());
    if (d != null) {
      final DateTime moment = d.subtract(Duration(minutes: m));
      final Duration attente = moment.difference(DateTime.now());
      if (!attente.isNegative) {
        await Future<void>.delayed(attente);
      }
    }

    if (!_arrete) {
      _dmTraitees.add('$m');
      _majDM(n);
      await _mettreAJourCharlesFerrero(c, periode: 'DM-$m');
    }

    _dmTravail = false;
    enCours = false;
    _prevenir();
    _programmerDM();
    _programmerTardifs();
    _sauver();
    _majEntree();
  }

  void _majDM(int n) {
    if (suivi.complets(n) < 1) return;
    final List<List<int>> nouvelle = _bases(_classement(n));
    final bool change = !_identique(_lignes['DM'], nouvelle);
    _lignes['DM'] = nouvelle;
    if (change) {
      _dmChangementJusquA = DateTime.now().add(const Duration(seconds: 10));
      _minuteurChangementDM?.cancel();
      _minuteurChangementDM = Timer(const Duration(seconds: 10), _prevenir);
    }
    _sauver();
  }

  bool _identique(List<List<int>>? a, List<List<int>> b) {
    if (a == null || a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].length != b[i].length) return false;
      for (int j = 0; j < a[i].length; j++) {
        if (a[i][j] != b[i][j]) return false;
      }
    }
    return true;
  }

  void _programmerTardifs() {
    if (_arrete) return;
    if (_minuteurTardif?.isActive ?? false) return;
    final InfoCourse? c = _courseVigueur();
    final InfosJour? i = infos;
    if (c == null || i == null) return;
    final int n = numeroCourseVigueur(i);

    final DateTime maintenant = DateTime.now();
    final DateTime? d = CalendrierLectures.depart(c, maintenant);
    if (d == null) return;

    final DateTime debut = d.subtract(const Duration(minutes: _tardifDebutMin));
    final DateTime fin = d.subtract(const Duration(minutes: _tardifFinMin));
    if (!maintenant.isBefore(fin)) return;

    final Duration attente =
        debut.isAfter(maintenant) ? debut.difference(maintenant) : Duration.zero;

    _minuteurTardif = Timer(attente, () {
      if (_arrete) return;
      _relireTardifs(n);
      _minuteurTardif = Timer.periodic(_tardifIntervalle, (t) {
        if (_arrete || !DateTime.now().isBefore(fin)) {
          t.cancel();
          return;
        }
        _relireTardifs(n);
      });
    });
  }

  Future<void> _relireTardifs(int n) async {
    if (_arrete || _sitesEnCours) return;
    final InfosJour? i = infos;
    final InfoCourse? c = _courseVigueur();
    if (i == null || c == null) return;
    if (!_fenetreOuverte(c, DateTime.now())) return;

    _sitesEnCours = true;
    _prevenir();
    try {
      await suivi.relireSeuls(i, _sitesTardifs);
      await _executerPeriodeActualisation(c, periode: 'TARDIF');
    } finally {
      _sitesEnCours = false;
    }
    if (_arrete) return;

    _majDM(n);
    _majToca(n);
    _prevenir();
    _sauver();
  }

  bool _fenetreOuverte(InfoCourse c, DateTime maintenant) {
    final DateTime? d = CalendrierLectures.depart(c, maintenant);
    if (d == null || !maintenant.isBefore(d)) return false;
    for (final MapEntry<String, int> p in _fenetresSynthese.entries) {
      final DateTime periode = d.subtract(Duration(minutes: p.value));
      final DateTime debut =
          periode.subtract(const Duration(minutes: _avanceRecherche));
      final DateTime fin =
          periode.add(const Duration(minutes: _graceRecherche));
      if (!maintenant.isBefore(debut) && maintenant.isBefore(fin)) return true;
    }
    for (final int m in _minutesDM) {
      final DateTime moment = d.subtract(Duration(minutes: m));
      final DateTime debut =
          moment.subtract(Duration(minutes: _avanceDMde(m)));
      final DateTime fin = moment.add(Duration(minutes: _graceDMde(m)));
      if (!maintenant.isBefore(debut) && maintenant.isBefore(fin)) return true;
    }
    return false;
  }

  DateTime _suivante(bool lonaciOk) {
    final DateTime maintenant = DateTime.now();
    final InfosJour? i = infos;
    if (!lonaciOk ||
        i == null ||
        (i.course1 == null && i.course2 == null) ||
        !i.complet) {
      return maintenant.add(const Duration(minutes: 10));
    }
    final DateTime? prochaine = CalendrierLectures.prochaine(i, maintenant);
    if (prochaine != null) return prochaine;
    return DateTime(maintenant.year, maintenant.month, maintenant.day + 1, 6);
  }

  void _programmer(DateTime quand) {
    _minuteurLectures?.cancel();
    Duration attente = quand.difference(DateTime.now());
    if (attente.isNegative) attente = const Duration(minutes: 1);
    _minuteurLectures = Timer(attente, _surLectureProgrammee);
  }

  void _surLectureProgrammee() {
    if (enCours) {
      _programmer(DateTime.now().add(const Duration(minutes: 1)));
      return;
    }
    _cycle();
  }

  void _programmerDepart() {
    _minuteurDepart?.cancel();
    final InfosJour? i = infos;
    if (i == null || _arrete) return;
    final DateTime maintenant = DateTime.now();
    DateTime? prochain;
    for (final InfoCourse? c in [i.course1, i.course2]) {
      if (c == null || c.terminee) continue;
      final DateTime? d = CalendrierLectures.depart(c, maintenant);
      if (d == null || !d.isAfter(maintenant)) continue;
      if (prochain == null || d.isBefore(prochain)) prochain = d;
    }
    if (prochain == null) return;
    _minuteurDepart = Timer(prochain.difference(maintenant), () {
      _prevenir();
      _programmerArrivee();
      _programmerDepart();
    });
  }

  void _prevenir() {
    if (!_arrete) notifyListeners();
  }

  Map<String, dynamic> _versJson(InfoCourse c) => {
        'reference': c.reference,
        'hippodrome': c.hippodrome,
        'nom': c.nom,
        'heure': c.heure,
        'discipline': c.discipline,
        'distance': c.distance,
        'partants': c.partants,
        'arrivee': c.arrivee,
        'nonPartants': c.nonPartants,
      };

  InfoCourse _depuisJson(Map<String, dynamic> m) => InfoCourse(
        reference: m['reference'] as String,
        hippodrome: m['hippodrome'] as String,
        nom: m['nom'] as String,
        heure: m['heure'] as String,
        discipline: m['discipline'] as String,
        distance: m['distance'] as String,
        partants: m['partants'] as String,
        arrivee: List<int>.from(m['arrivee'] as List),
        nonPartants: List<int>.from(m['nonPartants'] as List),
      );

  @override
  void dispose() {
    _arrete = true;
    _minuteurLectures?.cancel();
    _minuteurArrivee?.cancel();
    _minuteurDepart?.cancel();
    _minuteurPeriode?.cancel();
    _minuteurDM?.cancel();
    _minuteurChangementDM?.cancel();
    _minuteurTardif?.cancel();
    super.dispose();
  }
}
