import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'calendrier_lectures.dart';
import 'chargeur_page.dart';
import 'extracteur_cotes.dart';
import 'genybet_auto_odds_service.dart';
import 'lecteur_lonacionline.dart';
import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';
import '../collecteur/collecteur_principal.dart';
import 'points_sites.dart';
import 'rappels_lecture.dart';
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

class _Passage {
  const _Passage({
    required this.cle,
    required this.id,
    required this.moment,
    required this.fin,
    this.seulementEcrire = false,
  });

  final String cle;
  final String id;
  final DateTime moment;
  final DateTime fin;
  final bool seulementEcrire;
}

class Planificateur extends ChangeNotifier {
  Planificateur(this.lecteur, this.suivi) {
    suivi.surLecture = _surSiteLu;
  }

  final LecteurSite lecteur;
  final SuiviSites suivi;
  final GenybetAutoOddsService _genybet = GenybetAutoOddsService();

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

  InfoCourse? _suivie;
  int _tentatives = 0;
  final Set<String> _archivees = {};
  final Set<String> _sansArrivee = {};
  final Set<String> _periodesFaites = {};

  Future<bool> _fileHistorique = Future<bool>.value(true);

  bool _dmTravail = false;
  bool _sitesEnCours = false;
  DateTime? _dmChangementJusquA;
  Timer? _minuteurChangementDM;
  // Heure de fin du rafraîchissement de dernière minute (affichée jusqu'à la fin de la course)
  DateTime? _heureDMFin;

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
  // Jours de connexion : une date est notée à chaque lecture LONACI réussie
  static const String _cleJoursConnectes = 'jours_connectes_v1';
  // Détails de course conservés dans l'historique (affichés dans le zoom)
  static const List<String> _detailsCourse = [
    'nom',
    'hippodrome',
    'discipline',
    'distance',
    'partants',
  ];
  // Durée de conservation de l'historique et des jours de connexion
  static const int _joursHistorique = 730;

  static const Map<String, int> _fenetresSynthese = {
    '45': 45,
    'H1': 60,
    'H2': 120,
  };

  static const List<int> _lecturesSynthese = [10];
  static const int _graceLecture = 3;

  // Dernière minute : un seul rafraîchissement, à -30 min
  static const List<int> _minutesDM = [30];

  static const Map<int, int> _avanceDMParMinute = {30: 10, 15: 5};
  static const Map<int, int> _graceDMParMinute = {30: 5, 15: 7};

  // Essais d'arrivée : 10, 20 et 30 min après le départ, puis arrêt
  static const List<int> _decalagesArrivee = [10, 20, 25, 30];
  // Au-delà de la dernière tentative : aucun nouvel essai (la course passe en « sans arrivée »)
  static const int _intervalleArrivee = 5;
  static const int _dureeMaxArrivee = 30;

  static const Set<String> _sitesTardifs = {'Equidia'};
  static const int _tardifDebutMin = 20;
  static const int _tardifFinMin = 5;
  static const Duration _tardifIntervalle = Duration(minutes: 2);

  static const int _avanceRecherche = 16;
  static const int _graceRecherche = 10;

  List<List<int>> ligne(String cle) {
    if (cle == 'TOCA') return const [];
    if (!_lignesAffichees) return const [];
    return _lignes[cle] ?? const [];
  }

  // Ronds et ovales affichés seulement pour la course en cours, celle qui les a calculés.
  // Après une arrivée, ou pour la course suivante avant son propre calcul, rien ne s'affiche.
  bool get _lignesAffichees {
    final InfoCourse? c = _courseVigueur();
    return c != null && c.reference == _refSynthese;
  }

  CoteGrille20 coteCheval(int numero) {
    return _cotesZone4[numero] ?? CoteGrille20(numero: numero);
  }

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

  DateTime? get heureDMFin => _lignesAffichees ? _heureDMFin : null;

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
    return '$lignes\nCotes : $_diagCotes';
  }

  void _etape(int n, EtatEtape e, String texte) {
    _etapes[n] = e;
    _detail[n] = texte;
  }

  bool get actualise => lectureLonaci || _sitesEnCours;

  Future<void> demarrer() async {
    await _charger();
    await _genybet.charger();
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
    }

    if (course == null) {
      _refCotesZone4 = '';
      _urlCotesZone4 = '';
      _cotesZone4.clear();
      return;
    }

    final String cle = _cleCourseDuJour(course);
    if (_refCotesZone4 != cle) {
      _refCotesZone4 = cle;
      _urlCotesZone4 = '';
      _cotesZone4.clear();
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
      final String? hd = m['heureDM'] as String?;
      _heureDMFin = hd == null ? null : DateTime.tryParse(hd);
      _dernierClassement =
          List<int>.from(m['dernierClassement'] as List? ?? const []);
      final dynamic s = m['suivie'];
      _suivie =
          s == null ? null : _depuisJson(Map<String, dynamic>.from(s as Map));
      // Les deux courses affichées sont restaurées, pour ne pas repartir de zéro au redémarrage
      infos = _infosDepuisJson(m['infos']);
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
          'cotesZone4': _cotesZone4.map((k, v) => MapEntry('$k', {
                'ancienne': v.ancienne,
                'nouvelle': v.nouvelle,
              })),
          'lignes': _lignes,
          'dmTraitees': _dmTraitees.toList(),
          'heureDM': _heureDMFin?.toIso8601String(),
          'dernierClassement': _dernierClassement,
          'suivie': _suivie == null ? null : _versJson(_suivie!),
          'infos': _infosVersJson(infos),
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
    // Si la lecture ne donne pas l'autre couche, on garde celle déjà affichée
    if (autre == null) {
      for (final InfoCourse? c in [infos?.course1, infos?.course2]) {
        if (c != null && c.reference != s.reference) {
          autre = c;
          break;
        }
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

  // Les cotes passent par GenybetAutoOddsService, qui garde l'adresse de chaque course
  Future<Map<int, double>?> _lireCotesGenybet(InfoCourse course) async {
    final Map<int, double>? res = await _genybet.lireCotes(course);
    _diagCotes = _genybet.diagnostic;
    return res;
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
  // Vrai si la valeur contient au moins une donnée (une valeur vide ne doit pas effacer l'existante)
  bool _contientDonnees(dynamic v) {
    if (v == null) return false;
    if (v is Map) return v.values.any(_contientDonnees);
    if (v is List) return v.isNotEmpty;
    return true;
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
        // Données mises à jour seulement si elles sont présentes : une lecture
        // incomplète (réseau faible) ne doit jamais effacer ce qui est déjà enregistré
        if (_contientDonnees(e['lignes'])) {
          (liste[i] as Map)['lignes'] = e['lignes'];
        }
        if (_contientDonnees(e['nonPartants'])) {
          (liste[i] as Map)['nonPartants'] = e['nonPartants'];
        }
        if (_contientDonnees(e['cotes'])) {
          (liste[i] as Map)['cotes'] = e['cotes'];
        }
        // Trio figé à l'arrivée de la course
        if (_contientDonnees(e['trio'])) {
          (liste[i] as Map)['trio'] = e['trio'];
        }
        if (_contientDonnees(e['trioRang'])) {
          (liste[i] as Map)['trioRang'] = e['trioRang'];
        }
        // Détails de course : complétés si l'entrée ne les avait pas encore
        for (final String k in _detailsCourse) {
          final String valeur = e[k]?.toString() ?? '';
          if (valeur.isNotEmpty) {
            (liste[i] as Map)[k] = valeur;
          }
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

  // Jour de connexion : noté à chaque lecture LONACI réussie, pour distinguer
  // un jour sans connexion d'un jour sans course
  void _marquerJourConnecte() {
    _fileHistorique = _fileHistorique.then((_) => _ecrireJourConnecte());
  }

  Future<bool> _ecrireJourConnecte() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<dynamic> liste = jsonDecode(
              prefs.getString(_cleJoursConnectes) ?? '[]') as List<dynamic>;
      final String jour = _jourIso();
      if (!liste.contains(jour)) liste.add(jour);

      final DateTime limite =
          DateTime.now().subtract(const Duration(days: _joursHistorique));
      liste.removeWhere((x) {
        final DateTime? d = DateTime.tryParse(x.toString());
        return d == null || d.isBefore(limite);
      });

      await prefs.setString(_cleJoursConnectes, jsonEncode(liste));
      return true;
    } catch (_) {
      return false;
    }
  }

  // Trio de la course, pris au moment où son arrivée est reçue (avant la suppression des pronostics)
  List<int> _trioCourse(InfoCourse c) =>
      PointsSites.instance.numerosTierce(c.reference);

  // Trio du système 2 (rang), figé au même moment
  List<int> _trioRangCourse(InfoCourse c) =>
      PointsSites.instance.numerosTierceRang(c.reference);

  Map<String, dynamic> _entree(InfoCourse c, {required bool avecArrivee}) => {
        'cle': _cle(c),
        'jour': _jourIso(),
        'heure': c.heure,
        'reference': c.reference,
        'nom': c.nom,
        'hippodrome': c.hippodrome,
        'discipline': c.discipline,
        'distance': c.distance,
        'partants': c.partants,
        'arrivee': avecArrivee ? c.arrivee : <int>[],
        'nonPartants': c.nonPartants,
        'lignes': {
          for (final String k in ['DM', '45', 'H1', 'H2'])
            k: _lignes[k] ?? const <List<int>>[],
          'TOCA': const <List<int>>[],
        },
        'cotes': {
          for (final int n in _cotesZone4.keys)
            '$n': _cotesZone4[n]!.nouvelle,
        },
        // Trio figé à l'arrivée : seulement quand la course est terminée
        if (avecArrivee) 'trio': _trioCourse(c),
        if (avecArrivee) 'trioRang': _trioRangCourse(c),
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
        'nom': c.nom,
        'hippodrome': c.hippodrome,
        'discipline': c.discipline,
        'distance': c.distance,
        'partants': c.partants,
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
    // Arrivée sauvegardée : pronostics, ronds et cotes sont effacés tout de suite
    _reinitialiserCases();
    return true;
  }

  // Abandon du suivi sans arrivée : rien n'est écrit dans l'historique. La course
  // sera complétée dès que l'arrivée apparaît dans une lecture (_completerSansArrivee)
  void _liberer() {
    final InfoCourse? s = _suivie;
    if (s == null) return;
    final String cle = _cle(s);
    _archivees.add(cle);
    _sansArrivee.add(cle);
    // Pronostics de la course conservés dans l'historique avant effacement
    _majEntree();
    _suivie = null;
    _tentatives = 0;
    _minuteurArrivee?.cancel();
    _reinitialiserCases();
  }

  bool _adopter() {
    final InfosJour? i = infos;
    if (i == null || _suivie != null) return false;
    for (final InfoCourse? c in [i.course1, i.course2]) {
      if (c == null || _archivees.contains(_cle(c))) continue;
      _suivie = c;
      _tentatives = 0;
      // Nouvelle course : les cases de la course précédente ne doivent plus servir
      _reinitialiserCases();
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
        } else if (_decalageArrivee(_tentatives) > _dureeMaxArrivee) {
          _liberer();
        } else {
          break;
        }
      } else if (!_adopter()) {
        break;
      }
    }
    _programmerArrivee();
  }

  // Délai après le départ de la tentative n : 10, 20, 30 min, puis plus aucun essai
  int _decalageArrivee(int n) {
    if (n < _decalagesArrivee.length) return _decalagesArrivee[n];
    return _decalagesArrivee.last +
        _intervalleArrivee * (n - _decalagesArrivee.length + 1);
  }

  void _programmerArrivee() {
    _minuteurArrivee?.cancel();
    final InfoCourse? s = _suivie;
    if (s == null || _arrete || _decalageArrivee(_tentatives) > _dureeMaxArrivee) {
      return;
    }
    final DateTime maintenant = DateTime.now();
    final DateTime? d = CalendrierLectures.depart(s, maintenant);
    if (d == null) return;
    final DateTime quand = d.add(Duration(minutes: _decalageArrivee(_tentatives)));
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

    await _lireLonaci(arrivee: true);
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
      await suivi.lancer(i, periode: periode);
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
    _prevenir();
    _sauver();
    return true;
  }

  Future<bool> _lireLonaci({bool arrivee = false}) async {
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
      _minuteurArrivee?.cancel();
      _reinitialiser();
      _refSynthese = '';
    }
    // 1. Navigateur interne (LONACI)
    InfosJour? lu;
    try {
      lu = await lecteur.lire();
    } catch (_) {
      lu = null;
    }
    // 2. Secours Google, seulement si besoin (voir _doitSecourir)
    if (_doitSecourir(lu, arrivee: arrivee)) {
      final InfosJour? parGoogle = await _lireParGoogle();
      if (parGoogle != null) {
        lu = lu == null ? parGoogle : lu.fusionner(parGoogle);
      }
    }
    if (lu == null || !_aDesCourses(lu)) {
      _etape(1, EtatEtape.echec, 'LONACI non lue : nouvel essai prévu');
      _prevenir();
      return false;
    }
    try {
      _appliquerLecture(lu);
      // Filet de sécurité : cases encore affichées pour une course terminée → effacées
      _effacerSiCourseTerminee();
      // Rappels H2 et H1 programmés à partir des heures de course lues
      RappelsLecture.programmer(lu);
      _marquerJourConnecte();
      _creerEntreesCaptees(lu);
      _completerSansArrivee();
      await _verifierArchivage();
      return true;
    } catch (_) {
      _etape(1, EtatEtape.echec, 'LONACI non lue : nouvel essai prévu');
      _prevenir();
      return false;
    }
  }

  bool _aDesCourses(InfosJour i) => i.course1 != null || i.course2 != null;

  // Secours Google : la lecture directe a échoué ou n'a rien donné. Pour l'arrivée,
  // Google n'intervient qu'à partir du 2e essai (20 min après le départ)
  bool _doitSecourir(InfosJour? lu, {required bool arrivee}) {
    if (lu == null || !_aDesCourses(lu)) return !arrivee || _tentatives >= 2;
    if (!arrivee) return false;
    final InfoCourse? s = _suivie;
    if (s == null || s.terminee) return false;
    final InfoCourse? vu = _trouver(lu, s.reference);
    return _tentatives >= 2 && (vu == null || !vu.terminee);
  }

  Future<InfosJour?> _lireParGoogle() async {
    try {
      final String? adresse = await CollecteurPrincipal.adresseLonaciDuJour();
      if (adresse == null) return null;
      return await LecteurLonacionline(adresse: adresse).lire();
    } catch (_) {
      return null;
    }
  }

  void _verifierCourse(InfoCourse c) {
    if (_refSynthese.isNotEmpty && _refSynthese != c.reference) {
      _reinitialiser();
    }
    _refSynthese = c.reference;
  }

  // Les cases appartiennent à la course _refSynthese : si elle est terminée, on les efface
  void _effacerSiCourseTerminee() {
    final InfosJour? i = infos;
    if (i == null || _refSynthese.isEmpty) return;
    final InfoCourse? c = _trouver(i, _refSynthese);
    if (c != null && c.terminee) _reinitialiserCases();
  }

  // Remise à zéro complète : pronostics, ovales et cotes (ils ne valent que pour la course lue)
  void _reinitialiserCases() {
    _reinitialiser();
    _cotesZone4.clear();
    _refCotesZone4 = '';
    _urlCotesZone4 = '';
    _sauver();
  }

  void _reinitialiser() {
    _lignes.clear();
    _dmTraitees.clear();
    _dmChangementJusquA = null;
    _heureDMFin = null;
    _dernierClassement = const [];
    _sauver();
  }

  List<_Passage> _passagesDe(DateTime d) {
    final List<_Passage> liste = [];
    for (final MapEntry<String, int> p in _fenetresSynthese.entries) {
      final DateTime periode = d.subtract(Duration(minutes: p.value));
      for (final int m in _lecturesSynthese) {
        final DateTime moment = periode.subtract(Duration(minutes: m));
        liste.add(_Passage(
          cle: p.key,
          id: '${p.key}-L$m',
          moment: moment,
          fin: moment.add(const Duration(minutes: _graceLecture)),
        ));
      }
      liste.add(_Passage(
        cle: p.key,
        id: '${p.key}-E',
        moment: periode,
        fin: periode.add(const Duration(minutes: _graceRecherche)),
        seulementEcrire: true,
      ));
    }
    return liste;
  }
    void _programmerPeriodes() {
    _minuteurPeriode?.cancel();
    final InfoCourse? c = _courseVigueur();
    if (c == null || _arrete) return;
    final DateTime maintenant = DateTime.now();
    final DateTime? d = CalendrierLectures.depart(c, maintenant);
    if (d == null) return;

    _Passage? retenu;
    DateTime? quand;
    for (final _Passage p in _passagesDe(d)) {
      if (_periodesFaites.contains(_clePeriode(c, p.id))) continue;
      // Démarrage tardif : la synthèse H2 ou 45 mn manquante est rattrapée tout de suite
      final bool nonFaite =
          (p.cle == 'H2' || p.cle == '45') && (_lignes[p.cle]?.isEmpty ?? true);
      final bool rattrapage =
          p.seulementEcrire && (p.cle == 'H2' || p.cle == '45') && nonFaite;
      if (!maintenant.isBefore(p.fin) && !rattrapage) continue;
      final DateTime evenement =
          p.moment.isAfter(maintenant) ? p.moment : maintenant;
      if (quand == null || evenement.isBefore(quand)) {
        quand = evenement;
        retenu = p;
      }
    }
    if (quand == null || retenu == null) return;

    final _Passage aLancer = retenu;
    _minuteurPeriode = Timer(quand.difference(maintenant), () {
      if (_arrete) return;
      if (enCours) {
        _minuteurPeriode =
            Timer(const Duration(minutes: 1), _programmerPeriodes);
        return;
      }
      _passagePeriode(aLancer);
    });
  }

  Future<void> _passagePeriode(_Passage p) async {
    if (_arrete) return;
    final InfoCourse? cv = _courseVigueur();
    if (cv != null) _periodesFaites.add(_clePeriode(cv, p.id));
    enCours = true;
    _prevenir();
    try {
      if (p.seulementEcrire) {
        // Rattrapage : si aucun site n'a été lu, on les lit avant la synthèse
        final InfosJour? iv = infos;
        if (iv != null &&
            cv != null &&
            suivi.complets(numeroCourseVigueur(iv)) < 1) {
          await _passageSites(forcer: true, periode: p.id);
        }
        // Synthèse (ovales) affichée à l'heure de la période, puis cotes relues
        _ecrirePeriode(p.cle);
        await _executerPeriodeActualisation(cv, periode: p.id);
      } else {
        await _passageSites(forcer: true, periode: p.id);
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
    // Les nouvelles cases appartiennent à cette course : les anciennes sont effacées avant
    _verifierCourse(c);
    // H2 : numéros classés par nombre de citations (sites de synthèse)
    final List<int> cl = cle == 'H2' ? _classementCitations(n) : _classement(n);
    if (cl.isEmpty) return;
    _dernierClassement = cl;
    _lignes[cle] = cle == 'H1'
        ? _basesH1(cl)
        : cle == '45'
            ? _seisPremiers(cl)
            : _dixChevaux(cl);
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

  List<int> _classementCitations(int n) {
    final Set<int> exclus = _exclus(n);
    return suivi
        .classementCitations(n)
        .where((k) => !exclus.contains(k))
        .toList();
  }

  // H2 : 10 numéros, les 5 premiers en haut, les 5 suivants en bas
  List<List<int>> _dixChevaux(List<int> cl) => [
        cl.take(5).toList(),
        cl.skip(5).take(5).toList(),
      ];

  // Dernière minute et 45 mn : 6 numéros sur une seule rangée
  List<List<int>> _seisPremiers(List<int> cl) => [
        cl.take(6).toList(),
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
    // Un passage déjà traité ne se relance pas (évite le double rafraîchissement)
    if (_arrete || _dmTraitees.contains('$m')) return;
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
      // Heure de fin du rafraîchissement, affichée jusqu'à la fin de la course
      if (suivi.complets(n) >= 1) _heureDMFin = DateTime.now();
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
    final List<List<int>> nouvelle = _seisPremiers(_classement(n));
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

  Map<String, dynamic>? _infosVersJson(InfosJour? j) => j == null
      ? null
      : {
          'course1': j.course1 == null ? null : _versJson(j.course1!),
          'course2': j.course2 == null ? null : _versJson(j.course2!),
        };

  InfosJour? _infosDepuisJson(dynamic v) {
    if (v is! Map) return null;
    final Map<String, dynamic> m = Map<String, dynamic>.from(v);
    final dynamic a = m['course1'];
    final dynamic b = m['course2'];
    return InfosJour(
      course1:
          a == null ? null : _depuisJson(Map<String, dynamic>.from(a as Map)),
      course2:
          b == null ? null : _depuisJson(Map<String, dynamic>.from(b as Map)),
    );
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
