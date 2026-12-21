import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../collecteur/collecteur_principal.dart';
import '../data/sites_par_defaut.dart';
import '../models/site.dart';
import '../services/calendrier_lectures.dart';
import '../services/extracteur_cotes.dart';
import '../services/lecteur_genybet.dart';
import '../services/lecteur_frequence_turf.dart';
import '../services/lecteur_lebossduturf.dart';
import '../services/lecteur_lonacionline.dart';
import '../services/lecteur_pronostic.dart';
import '../services/lecteur_site.dart';
import '../services/lecteur_turf_pronostics.dart';
import '../services/lecteur_turfbzh.dart';
import '../services/numeros_a_ecarter.dart';
import '../services/planificateur.dart';
import '../services/points_sites.dart';
import '../services/service_premier_plan.dart';
import '../services/stockage_sites.dart';
import '../services/suivi_sites.dart';
import '../theme/app_theme.dart';
import '../widgets/dialogue_site.dart';
import '../widgets/section_categorie.dart';
import 'ecran_code.dart';
import 'historique_screen.dart';

const String _telephone = '+235  05 05 71 72 73';
const Color _couleurTelephone = Color(0xFF1E88E5);
const Color _couleurHeureCourse = Color(0xFFE53935);

// Règle provisoire : la liste iTurf (interdits du quinté) est utilisée pour la course suivie.
// À remplacer quand la règle exacte pour reconnaître le quinté sera décidée.
const bool _courseEstQuinte = true;

const Set<String> _sitesSpecifiques = {
  'Genybet',
  'Turf.bzh',
  'Le Boss du Turf',
  'Turf-Pronostics',
  'Fréquence Turf',
};

List<LecteurPronostic> _tousLesLecteurs() {
  return [
    LecteurGenybet(),
    LecteurTurfBzh(),
    LecteurLeBossDuTurf(),
    LecteurTurfPronostics(),
    LecteurFrequenceTurf(),
    for (final Site s in sitesParDefaut)
      if (!_sitesSpecifiques.contains(s.nom))
        CollecteurPrincipal(s.nom, categorie: s.categorie),
  ];
}

const Map<String, List<int>> _fenetres = {
  '45': [45, 30],
  'H1': [60, 45],
  'H2': [120, 60],
  'DM': [45, 0],
};

const Map<String, int> _duree = {
  '45': 45,
  'H1': 60,
  'H2': 60,
  'DM': 45,
};

class _Compte {
  const _Compte(this.minutes, this.secondes);

  final int minutes;
  final int secondes;

  String get secondesTexte => secondes.toString().padLeft(2, '0');
}

_Compte? _compte(String cle, DateTime? depart, DateTime maintenant) {
  if (depart == null) return null;
  final List<int> f = _fenetres[cle]!;
  final DateTime debut = depart.subtract(Duration(minutes: f[0]));
  final DateTime fin = depart.subtract(Duration(minutes: f[1]));
  if (maintenant.isBefore(debut) || !maintenant.isBefore(fin)) return null;
  final DateTime finCycle = debut.add(Duration(minutes: _duree[cle]!));
  Duration reste = finCycle.difference(maintenant);
  if (reste.isNegative) reste = Duration.zero;
  return _Compte(reste.inMinutes, reste.inSeconds % 60);
}

DateTime? _departVigueur(InfosJour? i) {
  if (i == null) return null;
  final InfoCourse? c = numeroCourseVigueur(i) == 1 ? i.course1 : i.course2;
  if (c == null || c.terminee) return null;
  return CalendrierLectures.depart(c, DateTime.now());
}

Color _couleurDM(EtatDM e) {
  switch (e) {
    case EtatDM.travail:
      return const Color(0xFF43A047);
    case EtatDM.changement:
      return const Color(0xFF1E88E5);
    case EtatDM.repos:
      return AppColors.texteSecondaire;
  }
}

Color _couleurActualisation(EtatEtape e) {
  switch (e) {
    case EtatEtape.enCours:
      return const Color(0xFF1E88E5);
    case EtatEtape.terminee:
      return const Color(0xFF43A047);
    case EtatEtape.attente:
    case EtatEtape.echec:
      return AppColors.texte;
  }
}

// Variation minimale (en unités de cote) pour considérer qu'une cote a bougé
const double _seuilVariation = 0.2;

// Vert : la cote baisse (le cheval prend de la valeur)
// Rouge : la cote monte (le cheval perd de la valeur)
// Bleu : variation inférieure au seuil, ou comparaison impossible
Color _couleurNouvelle(double? anc, double? nouv) {
  if (nouv == null || anc == null) return const Color(0xFF1E88E5);
  final double ecart = nouv - anc;
  if (ecart.abs() < _seuilVariation) return const Color(0xFF1E88E5);
  if (ecart < 0) return const Color(0xFF43A047);
  return const Color(0xFFE53935);
}

// Type d'un numéro de la zone ÉCARTÉS : rejeté par les sites (rouge),
// ou non-partant (gris). Le non-partant l'emporte si les deux s'appliquent.
enum _TypeEcarte { ecarte, nonPartant }

class _Ecarte {
  const _Ecarte(this.numero, this.type);

  final int numero;
  final _TypeEcarte type;
}

class AccueilScreen extends StatefulWidget {
  const AccueilScreen({super.key});

  @override
  State<AccueilScreen> createState() => _AccueilScreenState();
}

class _AccueilScreenState extends State<AccueilScreen>
    with SingleTickerProviderStateMixin {
  bool _fenetreOuverte = false;
  bool _actualisationEnCours = false;
  String _version = '';
  String _build = '';
  late List<Site> _sites;
  late final AnimationController _rotation;
  late final Planificateur _plan;
  late final SuiviSites _suivi;
  Timer? _horloge;
  bool _ecartesEnCours = false;
  String _refEcartes = '';
  List<int> _ecartes = const [];
  bool _zoomActif = false;
  bool _zoomEcartes = false;
  int? _zoneAgrandie;
  // Heure de la dernière actualisation terminée, affichée dans la 21e case
  String _heureMaj = '';

  @override
  void initState() {
    super.initState();
    PointsSites.instance.charger();
    ServicePremierPlan.initialiser();
    ServicePremierPlan.demanderPermissions();
    // Version complète (par exemple 1.0.0) et numéro de build entre parenthèses (par exemple (1))
    PackageInfo.fromPlatform().then((p) {
      if (!mounted) return;
      setState(() {
        _version = 'V${p.version}';
        _build = '(${p.buildNumber})';
      });
    });
    _sites = List.of(sitesParDefaut);
    _rotation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _suivi = SuiviSites(_tousLesLecteurs(), _adresseDe);
    _plan = Planificateur(LecteurLonacionline(), _suivi);
    _plan.addListener(_surPlan);
    _horloge = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final ModalRoute<dynamic>? route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return;
      setState(() {});
    });
    StockageSites.charger().then((s) {
      if (!mounted) return;
      setState(() => _sites = s);
      _plan.demarrer();
    });
  }

  @override
  void dispose() {
    _horloge?.cancel();
    _plan.removeListener(_surPlan);
    _rotation.dispose();
    _plan.dispose();
    _suivi.dispose();
    super.dispose();
  }

  void _surPlan() {
    final InfosJour? i = _plan.infos;
    if (i != null) PointsSites.instance.compterArrivees(i);

    // Vérifie s'il faut lire les numéros rejetés (une seule fois par course)
    _actualiserEcartes();

    if (_plan.actualise) {
      if (!_rotation.isAnimating) _rotation.repeat();
    } else {
      _rotation.stop();
      _rotation.value = 0;
    }

    final bool actuel = _plan.actualise;
    if (actuel && !_actualisationEnCours) {
      _actualisationEnCours = true;
      _bip(1);
    } else if (!actuel && _actualisationEnCours) {
      _actualisationEnCours = false;
      _heureMaj = _heureDe(DateTime.now());
      _bip(3);
    }
  }

  Future<void> _bip(int fois) async {
    for (int i = 0; i < fois; i++) {
      await SystemSound.play(SystemSoundType.alert);
      if (i < fois - 1) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
  }

  Future<void> _changerCode() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const EcranCode(mode: ModeCode.changement),
      ),
    );
  }

  void _ouvrirHistorique() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const HistoriqueScreen()),
    );
  }

  void _ouvrirFenetre() {
    if (!_fenetreOuverte) setState(() => _fenetreOuverte = true);
  }

  void _fermerFenetre() {
    if (_fenetreOuverte) setState(() => _fenetreOuverte = false);
  }

  void _ouvrirZoom() {
    if (!_zoomActif) {
      setState(() {
        _zoomActif = true;
        _zoomEcartes = false;
      });
    }
  }

  void _fermerZoom() {
    if (_zoomActif) setState(() => _zoomActif = false);
  }

  // Zone ÉCARTÉS : appui long pour ouvrir, referme les autres zooms
  void _ouvrirZoomEcartes() {
    if (!_zoomEcartes) {
      setState(() {
        _zoomEcartes = true;
        _zoomActif = false;
        _zoneAgrandie = null;
      });
    }
  }

  void _fermerZoomEcartes() {
    if (_zoomEcartes) setState(() => _zoomEcartes = false);
  }

  void _basculerZone(int n) {
    setState(() {
      _zoneAgrandie = _zoneAgrandie == n ? null : n;
      _zoomEcartes = false;
    });
  }

  // Course affichée dans la grille (1re ou 2e selon la vigueur)
  InfoCourse? _courseAffichee() {
    final InfosJour? i = _plan.infos;
    if (i == null) return null;
    return numeroCourseVigueur(i) == 1 ? i.course1 : i.course2;
  }

  // Non-partant signalé par LONACI pour la course affichée
  bool _estNonPartant(int numero) {
    return _courseAffichee()?.nonPartants.contains(numero) ?? false;
  }

  String _adresseDe(String nom) {
    for (final Site s in _sites) {
      if (s.nom == nom) return s.adresse;
    }
    return '';
  }

  void _sauver() => StockageSites.enregistrer(_sites);

  Future<void> _rafraichir() async {
    if (_plan.enCours) return;
    await _plan.forcer();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_plan.message),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _relancerSites() async {
    if (_plan.enCours) return;
    await _plan.relancerSites();
  }

  List<Site> _sitesDe(Categorie categorie) {
    return _sites.where((s) => s.categorie == categorie).map((s) {
      final EtatSite? etat = _suivi.etat(s.nom);
      return etat == null ? s : s.copyWith(etat: etat);
    }).toList();
  }

  void _ajouterSite(Categorie categorie) {
    afficherDialogueSite(
      context,
      categorie: categorie,
      onEnregistrer: (site) => setState(() {
        _sites.add(site);
        _sauver();
      }),
    );
  }

  void _editerSite(Site ancien) {
    afficherDialogueSite(
      context,
      siteExistant: ancien,
      categorie: ancien.categorie,
      onEnregistrer: (nouveau) => setState(() {
        final int i = _sites.indexWhere(
            (s) => s.nom == ancien.nom && s.categorie == ancien.categorie);
        if (i >= 0) _sites[i] = nouveau;
        _sauver();
      }),
    );
  }

  Future<void> _confirmerQuitter() async {
    final bool? quitter = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.carte,
        content: const Text(
          "Quitter l'application ?",
          style: TextStyle(color: AppColors.texte),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('NON', style: TextStyle(color: AppColors.accent)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('OUI', style: TextStyle(color: AppColors.accent)),
          ),
        ],
      ),
    );
    if (quitter == true) {
      await ServicePremierPlan.arreter();
      SystemNavigator.pop();
    }
  }

  String _ligneResultat(InfoCourse c) {
    if (c.terminee) return 'Arrivée : ${c.arrivee.join(' - ')}';
    final DateTime? depart = CalendrierLectures.depart(c, DateTime.now());
    final bool partie = depart != null && !DateTime.now().isBefore(depart);
    return partie ? 'Résultat : recherche en cours…' : 'Résultat : en attente';
  }

  Widget _reperesEtapes() {
    return GestureDetector(
      onLongPress: () {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_plan.resumeEtapes()),
            duration: const Duration(seconds: 5),
          ),
        );
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [_repere(1), const SizedBox(width: 3), _repere(2)],
          ),
          const SizedBox(height: 1),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [_repere(3), const SizedBox(width: 3), _repere(4)],
          ),
        ],
      ),
    );
  }

  Widget _repere(int n) {
    return Container(
      width: 11,
      height: 11,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: _couleurEtape(_plan.etape(n)),
      ),
      child: Text(
        '$n',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 7.5,
          fontWeight: FontWeight.bold,
          height: 1.0,
        ),
      ),
    );
  }

  Widget _arrivee(int numero) {
    final InfoCourse? c =
        numero == 1 ? _plan.infos?.course1 : _plan.infos?.course2;
    if (c == null || !c.terminee) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 30,
      bottom: 0,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          'Arrivée : ${c.arrivee.join(' - ')}',
          maxLines: 1,
          style: const TextStyle(
            color: AppColors.texte,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _texteCourse(int numero, {bool agrandie = false}) {
    final InfoCourse? c =
        numero == 1 ? _plan.infos?.course1 : _plan.infos?.course2;

    if (c == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '${numero == 1 ? '1re' : '2e'} course : '
            '${_plan.enCours ? 'lecture en cours…' : 'en attente'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: AppColors.texte,
                fontSize: 17,
                fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 3),
          Text(
            _plan.message,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: AppColors.texteSecondaire, fontSize: 14),
          ),
        ],
      );
    }

    final double f = agrandie ? 1.35 : 1.0;

    final String pastille = c.reference.replaceFirstMapped(
      RegExp(r'^(R\d+)(C\d+)$'),
      (m) => '${m[1]}\n${m[2]}',
    );

    final bool aDetail = c.distance.isNotEmpty;

    return Row(
      children: [
        Container(
          width: 58 * f,
          height: 58 * f,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.terminee
                ? const Color(0xFF4A4A4A)
                : const Color(0xFFEF8A2E),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            pastille.isEmpty ? '—' : pastille,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 19 * f,
              fontWeight: FontWeight.bold,
              height: 1.08,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    c.heure,
                    maxLines: 1,
                    style: TextStyle(
                      color: _couleurHeureCourse,
                      fontSize: 24 * f,
                      fontWeight: FontWeight.bold,
                      height: 1.0,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      c.hippodrome,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.texte,
                        fontSize: 15 * f,
                        fontWeight: FontWeight.bold,
                        height: 1.05,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 1),
              Text(
                c.nom,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.texte,
                  fontSize: 15 * f,
                  fontWeight: FontWeight.bold,
                  height: 1.05,
                ),
              ),
              if (aDetail)
                Text(
                  '${c.discipline} · ${c.distance} · ${c.partants} partants',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.texte,
                    fontSize: 14 * f,
                    height: 1.05,
                  ),
                ),
              if (!c.terminee)
                Text(
                  _ligneResultat(c),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.texte,
                    fontSize: 12.5 * f,
                    height: 1.05,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // Nombre de partants de la course en cours (20 par défaut si inconnu)
  int _nombrePartants() {
    final InfosJour? i = _plan.infos;
    if (i == null) return 20;
    final InfoCourse? c = numeroCourseVigueur(i) == 1 ? i.course1 : i.course2;
    final RegExpMatch? m = RegExp(r'\d+').firstMatch(c?.partants ?? '');
    final int? n = m == null ? null : int.tryParse(m.group(0)!);
    return n == null || n < 1 || n > 20 ? 20 : n;
  }

  Widget _caseCote(int numero, {required bool zoom}) {
    // Numéro au-delà du nombre de partants : rien n'est affiché
    if (numero > _nombrePartants()) {
      return const SizedBox.shrink();
    }

    final double tailleNumero = zoom ? 18 : 16;
    final double tailleAncienne = zoom ? 16 : 14;
    final double tailleNouvelle = zoom ? 23 : 19;

    final CoteGrille20 data = _plan.coteCheval(numero);
    final double? anc = data.ancienne;
    final double? nouv = data.nouvelle;
    final Color couleurCote = _couleurNouvelle(anc, nouv);
    // Non-partant signalé par LONACI : NP à la place du tiret
    final bool np = _estNonPartant(numero);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: zoom ? _fermerZoom : _ouvrirZoom,
      onLongPress: zoom ? _fermerZoom : null,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.carte,
          border: Border.all(color: AppColors.bordure, width: 0.7),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$numero',
                maxLines: 1,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: tailleNumero,
                  fontWeight: FontWeight.bold,
                  height: 1.0,
                ),
              ),
              Text(
                anc == null ? '—' : anc.toStringAsFixed(1),
                maxLines: 1,
                style: TextStyle(
                  color: AppColors.texteSecondaire,
                  fontSize: tailleAncienne,
                  fontWeight: FontWeight.bold,
                  height: 1.0,
                ),
              ),
              Text(
                nouv == null
                    ? (np ? 'NP' : '—')
                    : nouv.toStringAsFixed(1),
                maxLines: 1,
                style: TextStyle(
                  color: np ? AppColors.texteSecondaire : couleurCote,
                  fontSize: tailleNouvelle,
                  fontWeight: FontWeight.bold,
                  height: 1.0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bandeCotes(int debut, {required bool zoom}) {
    final int fin = debut == 15 ? 20 : debut + 6;
    final List<Widget> cases = [
      for (int n = debut; n <= fin; n++)
        Expanded(child: _caseCote(n, zoom: zoom)),
    ];
    // 21e case : heure du dernier rafraîchissement
    if (debut == 15) cases.add(Expanded(child: _caseHeure()));
    while (cases.length < 7) {
      cases.add(const Expanded(child: SizedBox()));
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: cases,
    );
  }

  Widget _caseHeure() {
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.carte,
        border: Border.all(color: AppColors.bordure, width: 0.7),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          _heureMaj.isEmpty ? '—' : _heureMaj,
          maxLines: 1,
          style: const TextStyle(
            color: AppColors.texte,
            fontSize: 15,
            fontWeight: FontWeight.bold,
            height: 1.0,
          ),
        ),
      ),
    );
  }

  Widget _grilleCotesZone4() {
    if (_zoomActif) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _bandeCotes(1, zoom: true)),
          Expanded(child: _bandeCotes(8, zoom: true)),
          Expanded(child: _bandeCotes(15, zoom: true)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _bandeCotes(1, zoom: false)),
        Expanded(child: _bandeCotes(8, zoom: false)),
        Expanded(child: _bandeCotes(15, zoom: false)),
      ],
    );
  }
    @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_zoomEcartes) {
          _fermerZoomEcartes();
          return;
        }
        if (_zoomActif) {
          _fermerZoom();
          return;
        }
        if (_zoneAgrandie != null) {
          setState(() => _zoneAgrandie = null);
          return;
        }
        if (_fenetreOuverte) {
          _fermerFenetre();
          return;
        }
        _confirmerQuitter();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Color(0xFF000000),
          statusBarIconBrightness: Brightness.light,
          systemNavigationBarColor: Color(0xFF000000),
          systemNavigationBarDividerColor: Color(0xFF000000),
          systemNavigationBarIconBrightness: Brightness.light,
          systemNavigationBarContrastEnforced: false,
        ),
        child: MediaQuery.withClampedTextScaling(
          minScaleFactor: 1.0,
          maxScaleFactor: 1.0,
          child: Scaffold(
            backgroundColor: AppColors.fond,
            body: ListenableBuilder(
              listenable:
                  Listenable.merge([_plan, _suivi, PointsSites.instance]),
              builder: (context, _) {
                return Container(
                  color: AppColors.fond,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _zone(
                            padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
                            enfant: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    GestureDetector(
                                      onLongPress: _ouvrirHistorique,
                                      child: const Padding(
                                        padding: EdgeInsets.symmetric(
                                            horizontal: 4, vertical: 1),
                                        child: Icon(Icons.menu_book_outlined,
                                            color: AppColors.texte, size: 19),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        dateDuJour(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppColors.texte,
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          height: 1.05,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                          minWidth: 26, minHeight: 24),
                                      icon: const Icon(Icons.lock_outline,
                                          color: AppColors.texte, size: 19),
                                      onPressed: _changerCode,
                                    ),
                                    const SizedBox(width: 4),
                                    _reperesEtapes(),
                                  ],
                                ),
                                Row(
                                  children: [
                                    const SizedBox(width: 8),
                                    const Icon(Icons.phone,
                                        color: _couleurTelephone, size: 16),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: const Text(
                                          _telephone,
                                          maxLines: 1,
                                          style: TextStyle(
                                            color: _couleurTelephone,
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          _version,
                                          maxLines: 1,
                                          style: const TextStyle(
                                            color: AppColors.texteSecondaire,
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            height: 1.0,
                                          ),
                                        ),
                                        Text(
                                          _build,
                                          maxLines: 1,
                                          style: const TextStyle(
                                            color: AppColors.texteSecondaire,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            height: 1.0,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          _zone(
                            hauteur: _zoneAgrandie == 1 ? 150 : 84,
                            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                            enfant: Stack(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(right: 30),
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _basculerZone(1),
                                    child: _texteCourse(1,
                                        agrandie: _zoneAgrandie == 1),
                                  ),
                                ),
                                _arrivee(1),
                                Positioned(
                                  top: 0,
                                  right: 0,
                                  child: GestureDetector(
                                    onTap: _fermerFenetre,
                                    onLongPress: _ouvrirFenetre,
                                    child: Icon(
                                      _fenetreOuverte
                                          ? Icons.keyboard_arrow_up
                                          : Icons.keyboard_arrow_down,
                                      color: AppColors.texte,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          _zone(
                            hauteur: _zoneAgrandie == 2 ? 150 : 84,
                            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                            enfant: Stack(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(right: 30),
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _basculerZone(2),
                                    child: _texteCourse(2,
                                        agrandie: _zoneAgrandie == 2),
                                  ),
                                ),
                                _arrivee(2),
                                Positioned(
                                  top: 0,
                                  right: 0,
                                  child: GestureDetector(
                                    onLongPress: _rafraichir,
                                    child: AnimatedBuilder(
                                      animation: _rotation,
                                      builder: (context, child) {
                                        return Transform.rotate(
                                          angle:
                                              _rotation.value * 2 * 3.14159265,
                                          child: child,
                                        );
                                      },
                                      child: Icon(
                                        Icons.refresh,
                                        color: _couleurActualisation(
                                            _plan.etape(2)),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          _zone(
                            hauteur: _zoomActif ? 220 : 136,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 5),
                            enfant: _grilleCotesZone4(),
                          ),

                          Expanded(
                            child:
                                _fenetreOuverte ? _vueSites() : _vueGrille(),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _vueSites() {
    final int n = _plan.numeroVigueur;
    final String? provisoire = _suivi.syntheseProvisoire(n);
    final int coursesPassees = _coursesPassees();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onLongPress: _relancerSites,
          child: _zone(
            hauteur: 64,
            enfant: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        provisoire ?? 'Sites complets',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: AppColors.texte, fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('${_suivi.complets(n)} sur ${_suivi.total}',
                        maxLines: 1,
                        style: const TextStyle(
                            color: AppColors.texte,
                            fontSize: 13,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                          _suivi.statut.isEmpty ? _plan.message : _suivi.statut,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: AppColors.texteSecondaire, fontSize: 12)),
                    ),
                    Text('Courses : $coursesPassees',
                        maxLines: 1,
                        style: const TextStyle(
                            color: AppColors.texte,
                            fontSize: 12,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              SectionCategorie(
                titre: 'COTES EN TEMPS RÉEL',
                sites: _sitesDe(Categorie.cotes),
                onAjouter: () => _ajouterSite(Categorie.cotes),
                onEditer: _editerSite,
                affichageDe: _suivi.affichage,
                pointsDe: (s) => PointsSites.instance.points(s.nom),
                reponsesDe: (s) => _suivi.compteursDe(s.nom).reponses,
                couchesDe: (s) => _suivi.compteursDe(s.nom).couches,
              ),
              SectionCategorie(
                titre: 'MUSIQUE ET STATISTIQUES',
                sites: _sitesDe(Categorie.musique),
                onAjouter: () => _ajouterSite(Categorie.musique),
                onEditer: _editerSite,
                affichageDe: _suivi.affichage,
                pointsDe: (s) => PointsSites.instance.points(s.nom),
                reponsesDe: (s) => _suivi.compteursDe(s.nom).reponses,
                couchesDe: (s) => _suivi.compteursDe(s.nom).couches,
              ),
              SectionCategorie(
                titre: 'SYNTHÈSE DE LA PRESSE',
                sites: _sitesDe(Categorie.presse),
                onAjouter: () => _ajouterSite(Categorie.presse),
                onEditer: _editerSite,
                affichageDe: _suivi.affichage,
                pointsDe: (s) => PointsSites.instance.points(s.nom),
                reponsesDe: (s) => _suivi.compteursDe(s.nom).reponses,
                couchesDe: (s) => _suivi.compteursDe(s.nom).couches,
              ),
              SectionCategorie(
                titre: 'STATS JOCKEYS / ENTRAÎNEURS & ARRIVÉES EN DIRECT',
                sites: _sitesDe(Categorie.jockeys),
                onAjouter: () => _ajouterSite(Categorie.jockeys),
                onEditer: _editerSite,
                affichageDe: _suivi.affichage,
                pointsDe: (s) => PointsSites.instance.points(s.nom),
                reponsesDe: (s) => _suivi.compteursDe(s.nom).reponses,
                couchesDe: (s) => _suivi.compteursDe(s.nom).couches,
              ),
            ],
          ),
        ),
      ],
    );
  }

  int _coursesPassees() {
    final InfosJour? i = _plan.infos;
    if (i == null) return 0;
    int n = 0;
    for (final InfoCourse? c in [i.course1, i.course2]) {
      if (c != null && c.terminee) n++;
    }
    return n;
  }

  // Lit une seule fois les numéros à ne pas jouer pour chaque course.
  // Appelée à chaque mise à jour du planificateur : ne fait rien si la course est déjà lue.
  // La liste est effacée quand la course est terminée ou absente.
  Future<void> _actualiserEcartes() async {
    if (_ecartesEnCours) return;
    final InfosJour? i = _plan.infos;
    final InfoCourse? c =
        i == null ? null : (numeroCourseVigueur(i) == 1 ? i.course1 : i.course2);

    // Pas de course, ou course terminée : on efface
    if (c == null || c.terminee) {
      if (_refEcartes.isNotEmpty || _ecartes.isNotEmpty) {
        _refEcartes = '';
        setState(() => _ecartes = const []);
      }
      return;
    }

    // Course déjà lue : on ne relit pas
    if (_refEcartes == c.reference) return;

    // Nouvelle course : on efface, puis on lit une seule fois
    _refEcartes = c.reference;
    _ecartesEnCours = true;
    setState(() => _ecartes = const []);
    final String refLue = c.reference;
    try {
      final Set<int> trouves = await NumerosAEcarter.lire(
        c,
        DateTime.now(),
        estQuinte: _courseEstQuinte,
      );
      // Ignore le résultat si la course a changé pendant la lecture
      if (!mounted || _refEcartes != refLue) return;
      setState(() => _ecartes = trouves.toList()..sort());
    } catch (_) {
      // En cas d'échec, la liste reste vide pour cette course
    } finally {
      _ecartesEnCours = false;
    }
  }

  // Numéros de la zone ÉCARTÉS : délaissés et interdits lus, plus les non-partants
  // de la course suivie. 12 au maximum. Un non-partant est marqué comme tel.
  List<_Ecarte> _ecartesAffiches() {
    final InfoCourse? c = _courseAffichee();
    final Set<int> nonPartants = c == null ? <int>{} : c.nonPartants.toSet();
    final List<int> tous = ({..._ecartes, ...nonPartants})
        .where((n) => n >= 1 && n <= 20)
        .toList()
      ..sort();
    return tous
        .take(12)
        .map((n) => _Ecarte(
              n,
              nonPartants.contains(n)
                  ? _TypeEcarte.nonPartant
                  : _TypeEcarte.ecarte,
            ))
        .toList();
  }

  Widget _vueGrille() {
    final DateTime maintenant = DateTime.now();
    final DateTime? depart = _departVigueur(_plan.infos);

    return LayoutBuilder(
      builder: (context, contraintes) {
        final double largeurDispo =
            contraintes.maxWidth - 2 - 8 - 14 - 4 - 56 - 14;
        final double largeurMax =
            (largeurDispo / 5.6).floorToDouble().clamp(28.0, 52.0);

        final double hauteurDispo =
            ((contraintes.maxHeight - 112) / 5).floorToDouble();
        final double largeurSelonHauteur = (hauteurDispo / 1.2).floorToDouble();

        final double brut = largeurSelonHauteur < largeurMax
            ? largeurSelonHauteur
            : largeurMax;
        final double largeur = brut < 40 ? 40 : brut;
        final double hauteur = largeur * 1.2;

        final _Compte? cDM = _compte('DM', depart, maintenant);

        return Container(
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.bordure),
            borderRadius: BorderRadius.circular(6),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: Column(
              children: [
                _ligne(
                    groupes: const [2, 3],
                    base: true,
                    bouton: null,
                    compte: cDM,
                    contenu: _plan.ligne('DM').skip(1).toList(),
                    largeur: largeur,
                    hauteur: hauteur,
                    trait: true,
                    etatDM: _plan.etatDM,
                    libelles: const ['COUPLÉ', 'TIERCÉ']),
                _ligne(
                    groupes: const [3, 2],
                    base: false,
                    bouton: '45\nmn',
                    compte: _compte('45', depart, maintenant),
                    contenu: _plan.ligne('45'),
                    largeur: largeur,
                    hauteur: hauteur,
                    trait: true,
                    legende: 'QUINTÉ'),
                _ligne(
                    groupes: const [1, 2, 3],
                    base: true,
                    marqueBase: false,
                    separateurs: false,
                    legende: 'H2 = deux heures · H1 = une heure · avant la course',
                    bouton: 'H1',
                    compte: _compte('H1', depart, maintenant),
                    contenu: _plan.ligne('H1'),
                    largeur: largeur,
                    hauteur: hauteur,
                    trait: true),
                _ligne(
                    groupes: const [3, 3],
                    base: false,
                    bouton: 'H2',
                    compte: _compte('H2', depart, maintenant),
                    contenu: _plan.ligne('H2'),
                    largeur: largeur,
                    hauteur: hauteur,
                    trait: false),
                // Zone ÉCARTÉS : appui long pour agrandir, appui long pour refermer
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onLongPress: _zoomEcartes
                      ? _fermerZoomEcartes
                      : _ouvrirZoomEcartes,
                  child: _ligneEcartes(
                    nums: _ecartesAffiches(),
                    largeur: largeur,
                    hauteur: _zoomEcartes ? hauteur * 1.35 : hauteur,
                    zoom: _zoomEcartes,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

String _heureDe(DateTime d) =>
    '${d.hour}h${d.minute.toString().padLeft(2, '0')}';

Color _couleurEtape(EtatEtape e) {
  switch (e) {
    case EtatEtape.attente:
      return const Color(0xFF757575);
    case EtatEtape.enCours:
      return const Color(0xFF1E88E5);
    case EtatEtape.terminee:
      return const Color(0xFF43A047);
    case EtatEtape.echec:
      return const Color(0xFFE53935);
  }
}

Widget _zone({
  double? hauteur,
  required Widget enfant,
  EdgeInsets padding = const EdgeInsets.all(10),
}) {
  return Container(
    height: hauteur,
    margin: const EdgeInsets.only(bottom: 8),
    padding: padding,
    decoration: BoxDecoration(
      border: Border.all(color: AppColors.bordure),
      borderRadius: BorderRadius.circular(8),
    ),
    child: enfant,
  );
}

Widget _ligne({
  required List<int> groupes,
  required bool base,
  String? bouton,
  _Compte? compte,
  required List<List<int>> contenu,
  required double largeur,
  required double hauteur,
  required bool trait,
  EtatDM etatDM = EtatDM.repos,
  bool marqueBase = true,
  bool separateurs = true,
  String? legende,
  List<String>? libelles,
}) {
  final Color couleur = _couleurDM(etatDM);

  return Container(
    padding: const EdgeInsets.fromLTRB(4, 1, 4, 1),
    decoration: BoxDecoration(
      border: trait
          ? const Border(
              bottom: BorderSide(color: AppColors.bordure, width: 0.5))
          : null,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (int i = 0; i < groupes.length; i++) ...[
                      if (i > 0)
                        base && separateurs
                            ? Container(
                                width: 1,
                                height: hauteur + 20,
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 3),
                                color: AppColors.bordure,
                              )
                            : const SizedBox(width: 8),
                      _groupe(groupes[i],
                          base: base,
                          marqueBase: marqueBase,
                          libelle: libelles != null && i < libelles.length
                              ? libelles[i]
                              : 'BASE',
                          largeur: largeur,
                          hauteur: hauteur,
                          nums: i < contenu.length ? contenu[i] : const []),
                    ],
                  ],
                ),
              ),
            ),
            const Icon(Icons.arrow_forward, size: 14, color: AppColors.texte),
            const SizedBox(width: 4),
            SizedBox(
              width: 56,
              child: Center(
                child: bouton != null
                    ? _boutonRond(bouton, compte: compte, largeur: largeur)
                    : compte != null
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('DÉPART',
                                  style: TextStyle(
                                      color: couleur,
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold)),
                              Text('${compte.minutes}',
                                  style: const TextStyle(
                                      color: AppColors.texte,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      height: 1.0)),
                              Text(compte.secondesTexte,
                                  style: const TextStyle(
                                      color: AppColors.texteSecondaire,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      height: 1.0)),
                            ],
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('DERNIÈRE',
                                  style: TextStyle(
                                      color: AppColors.texte,
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold)),
                              Text('MINUTE',
                                  style: TextStyle(
                                      color: AppColors.texte,
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold)),
                            ],
                          ),
              ),
            ),
          ],
        ),
        if (legende != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                legende,
                maxLines: 1,
                style: const TextStyle(
                  color: AppColors.texte,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

// Ligne du bas : numéros à ne pas jouer, en deux rangées de 6 rectangles qui
// occupent toute la largeur de l'ancienne zone des ovales. Cases vides si pas de numéro.
Widget _ligneEcartes({
  required List<_Ecarte> nums,
  required double largeur,
  required double hauteur,
  bool zoom = false,
}) {
  final List<_Ecarte?> cases =
      List.generate(12, (i) => i < nums.length ? nums[i] : null);

  return Container(
    padding: const EdgeInsets.fromLTRB(4, 1, 4, 1),
    child: Row(
      children: [
        Expanded(
          child: _grilleEcartes(cases, largeur, hauteur, zoom),
        ),
        const Icon(Icons.arrow_forward, size: 14, color: AppColors.texte),
        const SizedBox(width: 4),
        const SizedBox(
          width: 56,
          child: Center(
            child: Text(
              'ÉCARTÉS',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.texte,
                fontSize: 9,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

// 12 rectangles : 2 rangées de 6, séparées par une ligne fine. La largeur de la grille
// est celle de l'ancienne zone des ovales, et la hauteur est celle d'un ovale.
Widget _grilleEcartes(
    List<_Ecarte?> cases, double largeur, double hauteur, bool zoom) {
  final double largeurBloc = largeur * 6 + 8;
  final double hauteurRangee = (hauteur - 2) / 2;

  return SizedBox(
    width: largeurBloc,
    height: hauteur,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _rangeeEcartes(cases.sublist(0, 6), largeur, hauteurRangee, zoom),
        const SizedBox(height: 2),
        _rangeeEcartes(cases.sublist(6, 12), largeur, hauteurRangee, zoom),
      ],
    ),
  );
}

Widget _rangeeEcartes(
    List<_Ecarte?> cases, double largeur, double hauteurRangee, bool zoom) {
  return Row(
    children: [
      for (int i = 0; i < cases.length; i++)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 1),
            child: _caseEcarte(cases[i], hauteurRangee, zoom),
          ),
        ),
    ],
  );
}

// Rectangle : numéro en blanc, barre rouge pour un écarté (délaissé, interdit),
// barre grise suivie de NP pour un non-partant. Case vide si pas de numéro.
Widget _caseEcarte(_Ecarte? e, double hauteurCase, bool zoom) {
  final bool np = e?.type == _TypeEcarte.nonPartant;
  final Color couleurBarre = np ? const Color(0xFF9E9E9E) : const Color(0xFFE53935);
  final double taille = zoom ? 19 : 14;

  return Container(
    height: hauteurCase,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: AppColors.carte,
      border: Border.all(color: AppColors.bordure, width: 0.7),
      borderRadius: BorderRadius.circular(3),
    ),
    child: e == null
        ? null
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${e.numero}',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: taille,
                      decoration: TextDecoration.lineThrough,
                      decorationColor: couleurBarre,
                      decorationThickness: 2.5,
                    ),
                  ),
                  if (np)
                    TextSpan(
                      text: ' NP',
                      style: TextStyle(
                        color: AppColors.texteSecondaire,
                        fontWeight: FontWeight.bold,
                        fontSize: taille * 0.7,
                      ),
                    ),
                ],
              ),
            ),
          ),
  );
}

Widget _groupe(
  int n, {
  required bool base,
  bool marqueBase = true,
  required double largeur,
  required double hauteur,
  required List<int> nums,
  String libelle = 'BASE',
}) {
  final double pas = largeur * 0.87;
  final double largeurGroupe = largeur + (n - 1) * pas;

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: largeurGroupe,
        height: hauteur,
        child: Stack(
          children: [
            for (int i = 0; i < n; i++)
              Positioned(
                left: i * pas,
                top: 0,
                child: Container(
                  width: largeur,
                  height: hauteur,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.carte,
                    border: Border.all(color: AppColors.bordure),
                    borderRadius: BorderRadius.circular(largeur / 2),
                  ),
                  child: i < nums.length
                      ? Text(
                          '${nums[i]}',
                          style: TextStyle(
                            color: AppColors.texte,
                            fontWeight: FontWeight.bold,
                            fontSize: (largeur * 0.57).clamp(16.0, 27.0),
                          ),
                        )
                      : null,
                ),
              ),
          ],
        ),
      ),
      if (base && marqueBase) ...[
        const SizedBox(height: 2),
        Container(width: largeurGroupe, height: 2, color: AppColors.rouge),
        SizedBox(
          width: largeurGroupe,
          child: Center(
            child: Text(
              libelle,
              style: const TextStyle(
                color: AppColors.texte,
                fontSize: 10,
                fontWeight: FontWeight.bold,
                height: 1.0,
              ),
            ),
          ),
        ),
      ],
    ],
  );
}

Widget _boutonRond(String texte,
    {_Compte? compte, required double largeur}) {
  final double taille = (largeur * 0.38).clamp(11.0, 18.0);
  return Container(
    width: 48,
    height: 48,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: const Color(0xFF333333),
      border: Border.all(color: AppColors.bordure),
    ),
    child: compte == null
        ? Text(
            texte,
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: AppColors.texte,
                fontWeight: FontWeight.bold,
                fontSize: 13,
                height: 1.0),
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${compte.minutes}',
                style: TextStyle(
                    color: AppColors.texte,
                    fontWeight: FontWeight.bold,
                    fontSize: taille,
                    height: 1.0),
              ),
              Text(
                compte.secondesTexte,
                style: TextStyle(
                    color: AppColors.texteSecondaire,
                    fontWeight: FontWeight.bold,
                    fontSize: taille - 2,
                    height: 1.0),
              ),
            ],
          ),
  );
}
