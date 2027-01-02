import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import '../collecteur/collecteur_principal.dart';
import '../data/sites_par_defaut.dart';
import '../models/site.dart';
import '../services/calendrier_lectures.dart';
import '../services/config_sms.dart';
import '../services/extracteur_cotes.dart';
import '../services/lecteur_genybet.dart';
import '../services/lecteur_frequence_turf.dart';
import '../services/lecteur_lebossduturf.dart';
import '../services/lecteur_lonacionline.dart';
import '../services/lecteur_prono_turf_gratuit.dart';
import '../services/lecteur_pronostic.dart';
import '../services/lecteur_site.dart';
import '../services/lecteur_turf_pronostics.dart';
import '../services/lecteur_turfbzh.dart';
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
import 'page_sms.dart';

const String _telephone = '+225  05 05 71 72 73';
const Color _couleurTelephone = Color(0xFF1E88E5);
const Color _couleurHeureCourse = Color(0xFFE53935);

const Set<String> _sitesSpecifiques = {
  'Genybet',
  'Turf.bzh',
  'Le Boss du Turf',
  'Turf-Pronostics',
  'Fréquence Turf',
  'Prono-Turf-Gratuit',
};

List<LecteurPronostic> _tousLesLecteurs() {
  return [
    LecteurGenybet(),
    LecteurTurfBzh(),
    LecteurLeBossDuTurf(),
    LecteurTurfPronostics(),
    LecteurFrequenceTurf(),
    LecteurPronoTurfGratuit(),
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

// Favoris (moins de 10) : vert si la cote baisse, rouge si elle monte, bleu sous le seuil.
// Outsider et tocard : seule la partie entière compte ; bleu si elle ne change pas,
// vert si la cote baisse, rouge si elle monte.
Color _couleurNouvelle(double? anc, double? nouv) {
  if (nouv == null || anc == null) return const Color(0xFF1E88E5);
  if (nouv < 10) {
    final double ecart = nouv - anc;
    if (ecart.abs() < _seuilVariation) return const Color(0xFF1E88E5);
    if (ecart < 0) return const Color(0xFF43A047);
    return const Color(0xFFE53935);
  }
  if (anc.floor() == nouv.floor()) return const Color(0xFF1E88E5);
  if (nouv < anc) return const Color(0xFF43A047);
  return const Color(0xFFE53935);
}

// Catégories des cotes : favori, outsider, tocard, sans cote
const Color _couleurFavori = Color(0xFF43A047);
const Color _couleurOutsider = Color(0xFF1E88E5);
const Color _couleurTocard = Color(0xFFE53935);
const Color _couleurSansCote = Color(0xFF757575);

// Favori : 0 à 9,9 · Outsider : 10 à 19,9 · Tocard : 20 et plus · Sans cote : gris
Color _couleurCategorie(double? cote) {
  if (cote == null) return _couleurSansCote;
  if (cote < 10) return _couleurFavori;
  if (cote < 20) return _couleurOutsider;
  return _couleurTocard;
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
  bool _zoomActif = false;
  int? _zoneAgrandie;
  // Heure de la dernière actualisation terminée, affichée dans la 21e case
  String _heureMaj = '';
  // Heure de l'actualisation précédente, affichée en gris au-dessus dans la 21e case
  String _heureMajPrecedente = '';
  // Zone capturée pour le partage (le bouton Partager n'y figure pas)
  final GlobalKey _cleCapture = GlobalKey();

  @override
  void initState() {
    super.initState();
    PointsSites.instance.charger();
    ServicePremierPlan.initialiser();
    ServicePremierPlan.demanderPermissions();
    Permission.sms.request();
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

  // Moments de calcul des pronostics des deux courses (H1 à 60 mn, 45 mn et DM à 30 mn avant
  // le départ), en minutes depuis 1970, triés. Sert au SMS pour indiquer le prochain moment.
  List<int> _momentsCalcul(InfosJour i) {
    final List<int> moments = [];
    final DateTime maintenant = DateTime.now();
    for (final InfoCourse? c in [i.course1, i.course2]) {
      if (c == null) continue;
      final DateTime? depart = CalendrierLectures.depart(c, maintenant);
      if (depart == null) continue;
      for (final int mn in [60, 45, 30]) {
        moments.add(
            depart.subtract(Duration(minutes: mn)).millisecondsSinceEpoch ~/
                60000);
      }
    }
    moments.sort();
    return moments;
  }

  void _surPlan() {
    // Lignes à envoyer par SMS, mises à jour à chaque changement de synthèse
    final InfosJour? i = _plan.infos;
    // Toutes les courses du jour sont terminées : le SMS l'indique
    final bool finJournee = i != null &&
        i.complet &&
        i.course1!.terminee &&
        i.course2!.terminee;

    ConfigSms.mettreAJourLignes({
      'DM': _plan.ligne('DM').expand((g) => g).toList(),
      '45': _plan.ligne('45').expand((g) => g).toList(),
      'H1': _plan.ligne('H1').expand((g) => g).toList(),
      'MOMENTS': i == null ? <int>[] : _momentsCalcul(i),
      'FIN': finJournee ? <int>[1] : <int>[],
    });

    if (i != null) PointsSites.instance.compterArrivees(i);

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
      // L'heure précédente passe en gris, la nouvelle prend sa place
      _heureMajPrecedente = _heureMaj;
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

  // Cadenas : code d'accès demandé, puis page des numéros et du code SMS
  Future<void> _changerCode() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            const EcranCode(mode: ModeCode.verrou, retourSimple: true),
      ),
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const PageSms()),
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
      setState(() => _zoomActif = true);
    }
  }

  void _fermerZoom() {
    if (_zoomActif) setState(() => _zoomActif = false);
  }

  void _basculerZone(int n) {
    setState(() => _zoneAgrandie = _zoneAgrandie == n ? null : n);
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

  // Etat de chaque période à l'ouverture du rapport (pas d'historique)
  List<MapEntry<String, String>> _etatsPeriodes() {
    final DateTime maintenant = DateTime.now();
    final DateTime? depart = _departVigueur(_plan.infos);
    const Map<String, String> cles = {
      'H2': 'H2',
      'H1': 'H1',
      '45 mn': '45',
      'DM': 'DM',
    };
    const Map<String, int> avant = {
      'H2': 120,
      'H1': 60,
      '45 mn': 45,
      'DM': 30,
    };
    final List<MapEntry<String, String>> resultat = [];
    for (final String nom in ['H2', 'H1', '45 mn', 'DM']) {
      final String cle = cles[nom]!;
      String etat;
      if (depart == null) {
        etat = 'pas de course en cours';
      } else {
        final DateTime moment = depart.subtract(Duration(minutes: avant[nom]!));
        final bool affichee = _plan.ligne(cle).any((g) => g.isNotEmpty);
        if (maintenant.isBefore(moment)) {
          etat = 'à venir';
        } else if (affichee) {
          etat = 'OK';
        } else if (maintenant
            .isBefore(moment.add(const Duration(minutes: 15)))) {
          etat = 'en cours';
        } else {
          etat = '✗ problème : synthèse non affichée';
        }
      }
      resultat.add(MapEntry(nom, etat));
    }
    resultat.add(const MapEntry('Dernière minute', 'pas de synthèse programmée'));
    return resultat;
  }

  Widget _contenuRapport() {
    final List<String> etapes = _plan.resumeEtapes().split('\n');
    final List<MapEntry<String, String>> periodes = _etatsPeriodes();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final String ligne in etapes)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(
              ligne,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
        const SizedBox(height: 8),
        const Text(
          'PÉRIODES',
          style: TextStyle(
              color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 3),
        for (final MapEntry<String, String> p in periodes)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(
              '${p.key} : ${p.value}',
              style: TextStyle(
                color: p.value.startsWith('✗')
                    ? const Color(0xFFFF5252)
                    : Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
      ],
    );
  }

  void _afficherRapport() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        backgroundColor: const Color(0xFF111111),
        title: const Text(
          'Rapport',
          style: TextStyle(
              color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
        ),
        content: SingleChildScrollView(child: _contenuRapport()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text(
              'FERMER',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _reperesEtapes() {
    return GestureDetector(
      onLongPress: _afficherRapport,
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
        child: Column(
          children: [
            Expanded(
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
            // Trait de 6 px en bas de la case : catégorie de la nouvelle cote
            Container(height: 6, color: _couleurCategorie(nouv)),
          ],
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

  // 21e case : heure précédente en gris (en haut), heure actuelle en dessous
  Widget _caseHeure() {
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.carte,
        border: Border.all(color: AppColors.bordure, width: 0.7),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_heureMajPrecedente.isNotEmpty)
              Text(
                _heureMajPrecedente,
                maxLines: 1,
                style: const TextStyle(
                  color: AppColors.texteSecondaire,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  height: 1.0,
                ),
              ),
            Text(
              _heureMaj.isEmpty ? '—' : _heureMaj,
              maxLines: 1,
              style: const TextStyle(
                color: AppColors.texte,
                fontSize: 15,
                fontWeight: FontWeight.bold,
                height: 1.0,
              ),
            ),
          ],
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

  // Heure GMT actuelle et compte à rebours avant le départ de la course en vigueur
  // (heure de course lue sur la LONACI)
  Widget _blocGmtDepart() {
    final DateTime maintenant = DateTime.now();
    final DateTime utc = maintenant.toUtc();
    final String gmt =
        'GMT ${utc.hour.toString().padLeft(2, '0')}:${utc.minute.toString().padLeft(2, '0')}';
    final InfosJour? i = _plan.infos;
    String depart;
    if (i != null && i.complet && i.course1!.terminee && i.course2!.terminee) {
      depart = 'Courses terminées';
    } else {
      final DateTime? d = _departVigueur(i);
      if (d == null) {
        depart = 'Heure de course non lue';
      } else {
        Duration reste = d.difference(maintenant);
        if (reste.isNegative) reste = Duration.zero;
        final String minutes =
            (reste.inMinutes % 60).toString().padLeft(2, '0');
        depart = 'Départ dans ${reste.inHours}h$minutes';
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            gmt,
            maxLines: 1,
            style: const TextStyle(
              color: AppColors.texteSecondaire,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              height: 1.0,
            ),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            depart,
            maxLines: 1,
            style: const TextStyle(
              color: _couleurHeureCourse,
              fontSize: 13,
              fontWeight: FontWeight.bold,
              height: 1.0,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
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
                                      flex: 3,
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
                                    Expanded(
                                      flex: 2,
                                      child: _blocGmtDepart(),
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
                            child: _fenetreOuverte
                                ? _vueSites()
                                : GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onLongPress: _ouvrirDetail,
                                    child: _vueGrille(),
                                  ),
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

        // Couleur du contour de chaque bulle : catégorie de la nouvelle cote
        Color Function(int) couleurDe = (int n) =>
            _couleurCategorie(_plan.coteCheval(n).nouvelle);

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
                // Dernière minute : une seule rangée de 6 numéros, heure de fin en bulle
                _ligne(
                    groupes: const [6],
                    base: false,
                    bouton: null,
                    compte: cDM,
                    bulleHeure: _plan.heureDMFin,
                    contenu: _plan.ligne('DM'),
                    largeur: largeur,
                    hauteur: hauteur,
                    trait: true,
                    etatDM: _plan.etatDM,
                    couleurDe: couleurDe),
                // 45 mn : une seule rangée de 6 numéros
                _ligne(
                    groupes: const [6],
                    base: false,
                    bouton: '45\nmn',
                    compte: _compte('45', depart, maintenant),
                    contenu: _plan.ligne('45'),
                    largeur: largeur,
                    hauteur: hauteur,
                    trait: true,
                    couleurDe: couleurDe),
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
                    trait: true,
                    couleurDe: couleurDe),
                _ligne(
                    groupes: const [],
                    quinconce: true,
                    base: false,
                    bouton: 'H2',
                    compte: _compte('H2', depart, maintenant),
                    contenu: _plan.ligne('H2'),
                    largeur: largeur,
                    hauteur: hauteur,
                    trait: false,
                    couleurDe: couleurDe,
                    pied: _legendeCategories()),
                // Ligne Trio : texte sous le lexique, numéros des trois sites retenus
                _ligneTierce(),
              ],
            ),
          ),
        );
      },
    );
  }
      // Ligne Trio : sur une ligne, « Trio » et la légende superposés à gauche de chaque groupe
  Widget _ligneTierce() {
    final InfoCourse? c = _courseAffichee();
    final List<int> vote =
        c == null ? const [] : PointsSites.instance.numerosTierce(c.reference);
    final List<int> rang = c == null
        ? const []
        : PointsSites.instance.numerosTierceRang(c.reference);
    // Remontée d'environ 1 mm (décalage de -6) pour se placer juste sous le lexique
    return Transform.translate(
      offset: const Offset(0, -6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(child: _groupeTierce('vote', vote)),
                  Container(
                    width: 1,
                    height: 18,
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    color: AppColors.texteSecondaire,
                  ),
                  Flexible(child: _groupeTierce('rang', rang)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Un groupe du Trio : « Trio » au-dessus de la légende, puis les numéros colorés selon la cote
  Widget _groupeTierce(String legende, List<int> nums) {
    final List<InlineSpan> morceaux = [];
    if (nums.isEmpty) {
      morceaux.add(const TextSpan(text: '—'));
    } else {
      for (int i = 0; i < nums.length; i++) {
        if (i > 0) morceaux.add(const TextSpan(text: '  '));
        final double? cote = _plan.coteCheval(nums[i]).nouvelle;
        morceaux.add(TextSpan(
          text: '${nums[i]}',
          style: TextStyle(color: _couleurCategorie(cote)),
        ));
      }
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Trio',
              style: TextStyle(
                  color: AppColors.texteSecondaire,
                  fontSize: 13,
                  fontWeight: FontWeight.bold),
            ),
            Text(
              legende,
              style: const TextStyle(
                  color: AppColors.texteSecondaire, fontSize: 11),
            ),
          ],
        ),
        const SizedBox(width: 6),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(
                style: const TextStyle(
                    color: AppColors.texte,
                    fontSize: 18,
                    fontWeight: FontWeight.bold),
                children: morceaux,
              ),
              maxLines: 1,
            ),
          ),
        ),
      ],
    );
  }

  // Appui long sur les cercles : écran de partage (date et téléphone, course, cercles)
  void _ouvrirDetail() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ListenableBuilder(
          listenable: _plan,
          builder: (_, __) => _ecranDetail(),
        ),
      ),
    );
  }

  Widget _ecranDetail() {
    final int numero = _plan.numeroVigueur;
    return Scaffold(
      backgroundColor: AppColors.fond,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: RepaintBoundary(
                  key: _cleCapture,
                  child: Container(
                    color: AppColors.fond,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _zone(
                          enfant: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                dateDuJour(),
                                style: const TextStyle(
                                  color: AppColors.texte,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Row(
                                children: [
                                  const Icon(Icons.phone,
                                      color: _couleurTelephone, size: 16),
                                  const SizedBox(width: 6),
                                  Text(
                                    _telephone,
                                    style: const TextStyle(
                                      color: _couleurTelephone,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        _zone(enfant: _texteCourse(numero)),
                        Expanded(child: _vueGrille()),
                      ],
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Partager l\'image',
                      icon: const Icon(Icons.share, color: AppColors.texte),
                      onPressed: _partager,
                    ),
                    IconButton(
                      tooltip: 'Partager le texte (SMS)',
                      icon: const Icon(Icons.sms, color: AppColors.texte),
                      onPressed: _choisirLignePartage,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Capture de la zone (sans le bouton) puis partage de l'image
  Future<void> _partager() async {
    final RenderRepaintBoundary? frontiere = _cleCapture.currentContext
        ?.findRenderObject() as RenderRepaintBoundary?;
    if (frontiere == null) return;
    final ui.Image image = await frontiere.toImage(pixelRatio: 3);
    final octets = await image.toByteData(format: ui.ImageByteFormat.png);
    if (octets == null) return;
    final Directory dossier = await getTemporaryDirectory();
    final File fichier = File('${dossier.path}/course_pmu.png');
    await fichier.writeAsBytes(octets.buffer.asUint8List());
    await Share.shareXFiles(
      [XFile(fichier.path)],
      text: '${dateDuJour()} · $_telephone',
    );
  }

  // Lignes proposées pour le SMS, avec leur libellé
  static const Map<String, String> _libellesSms = {
    'DM': 'Dernière minute',
    '45': '45 mn',
    'H1': 'H1',
  };

  // Texte SMS : jour abrégé, date, heure de la course, ligne, puis numéros séparés par des tirets
  // (« — » si la ligne est vide)
  String _texteLigne(String cle) {
    const List<String> joursCourts = [
      'lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.',
    ];
    final DateTime d = DateTime.now();
    final String date =
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
    final String heure = _courseAffichee()?.heure ?? '';
    final List<String> nums =
        _plan.ligne(cle).expand((g) => g).map((n) => '$n').toList();
    final String numeros = nums.isEmpty ? '—' : nums.join('-');
    return [
      joursCourts[d.weekday - 1],
      date,
      heure,
      _libellesSms[cle] ?? cle,
      numeros,
    ].where((s) => s.isNotEmpty).join(' ');
  }

  // Choix de la ligne à envoyer par SMS
  Future<void> _choisirLignePartage() async {
    final String? choix = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        backgroundColor: AppColors.carte,
        title: const Text(
          'Ligne à envoyer',
          style: TextStyle(color: AppColors.texte),
        ),
        children: [
          for (final String cle in _libellesSms.keys)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, cle),
              child: Text(
                _libellesSms[cle]!,
                style: const TextStyle(color: AppColors.texte, fontSize: 16),
              ),
            ),
        ],
      ),
    );
    if (choix == null) return;
    await Share.share(_texteLigne(choix));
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

// Contour d'une bulle de synthèse : couleur de la catégorie de la cote ; bulle vide : bordure par défaut
Border _bordureNumero(int? numero, Color Function(int)? couleurDe) {
  if (numero == null || couleurDe == null) {
    return Border.all(color: AppColors.bordure);
  }
  return Border.all(color: couleurDe(numero), width: 2);
}

// Légende sous la ligne H2 : carrés de couleur et mots
Widget _legendeCategories() {
  Widget item(Color couleur, String texte) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, color: couleur),
        const SizedBox(width: 3),
        Text(
          texte,
          style: const TextStyle(
            color: AppColors.texte,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  return FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        item(_couleurFavori, 'favoris'),
        item(_couleurOutsider, 'outsider'),
        item(_couleurTocard, 'tocard'),
        item(_couleurSansCote, 'pas de cote'),
      ],
    ),
  );
}

// Compte à rebours de la dernière minute, posé sous la flèche (superposé, sans hauteur ajoutée)
Widget _compteSousFleche(_Compte compte, Color couleur) {
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text('DÉPART',
          textAlign: TextAlign.center,
          style: TextStyle(
              color: couleur,
              fontSize: 9,
              fontWeight: FontWeight.bold,
              height: 1.0)),
      Text('${compte.minutes}',
          textAlign: TextAlign.center,
          style: const TextStyle(
              color: AppColors.texte,
              fontSize: 14,
              fontWeight: FontWeight.bold,
              height: 1.0)),
      Text(compte.secondesTexte,
          textAlign: TextAlign.center,
          style: const TextStyle(
              color: AppColors.texteSecondaire,
              fontSize: 11,
              fontWeight: FontWeight.bold,
              height: 1.0)),
    ],
  );
}

Widget _ligne({
  required List<int> groupes,
  required bool base,
  String? bouton,
  _Compte? compte,
  DateTime? bulleHeure,
  required List<List<int>> contenu,
  required double largeur,
  required double hauteur,
  required bool trait,
  EtatDM etatDM = EtatDM.repos,
  bool marqueBase = true,
  bool separateurs = true,
  String? legende,
  Widget? pied,
  Color Function(int)? couleurDe,
  List<String>? libelles,
  bool quinconce = false,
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
              child: quinconce
                  ? _quinconce(
                      contenu: contenu,
                      largeur: largeur,
                      hauteur: hauteur,
                      couleurDe: couleurDe)
                  : FittedBox(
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
                          nums: i < contenu.length ? contenu[i] : const [],
                          couleurDe: couleurDe),
                    ],
                  ],
                ),
              ),
            ),
            // Flèche ; pour la dernière minute, le compte à rebours est superposé juste dessous
            SizedBox(
              width: 18,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Icon(Icons.arrow_forward,
                      size: 14, color: AppColors.texte),
                  if (bouton == null && compte != null)
                    Positioned(
                      left: -13,
                      top: 18,
                      child: SizedBox(
                        width: 40,
                        child: _compteSousFleche(compte, couleur),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            SizedBox(
              width: 56,
              child: Center(
                child: bouton != null
                    ? _boutonRond(bouton, compte: compte, largeur: largeur)
                    // Dernière minute : heure de fin en bulle, ou libellé tant qu'elle n'est pas connue
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (bulleHeure == null)
                              Column(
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
                            if (bulleHeure != null) _bulleHeure(bulleHeure),
                          ],
                        ),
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
        if (pied != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: pied,
          ),
      ],
    ),
  );
}

// Ligne H2 : 10 cercles en quinconce, 5 en haut et 5 en bas, sans chevauchement.
// Les numéros manquants restent vides.
Widget _quinconce({
  required List<List<int>> contenu,
  required double largeur,
  required double hauteur,
  Color Function(int)? couleurDe,
}) {
  final List<int> nums = contenu.expand((g) => g).take(10).toList();

  return LayoutBuilder(
    builder: (context, contraintes) {
      // Diamètre calculé sur la largeur réelle de la zone : 5 cercles en largeur (5,5 diamètres)
      final double diametre = contraintes.maxWidth / 5.5;
      final double pas = diametre;
      // Rangée du bas décalée d'un demi-pas : écart vertical de 0,866 diamètre
      final double decalageVertical = diametre * 0.866;
      // Hauteur de la zone : deux rangées (1,866 diamètre)
      final double hauteurZone = diametre * 1.866;

      Widget cercle(int? numero) {
        return Container(
          width: diametre,
          height: diametre,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.carte,
            border: _bordureNumero(numero, couleurDe),
          ),
          child: numero == null
              ? null
              : Text(
                  '$numero',
                  style: TextStyle(
                    color: AppColors.texte,
                    fontWeight: FontWeight.bold,
                    fontSize: (diametre * 0.45).clamp(14.0, 28.0),
                  ),
                ),
        );
      }

      final List<Widget> positions = [
        for (int i = 0; i < 10; i++)
          Positioned(
            left: i < 5 ? i * pas : (i - 5) * pas + pas / 2,
            top: i < 5 ? 0 : decalageVertical,
            child: cercle(i < nums.length ? nums[i] : null),
          ),
      ];

      return SizedBox(
        width: contraintes.maxWidth,
        height: hauteurZone,
        child: Stack(children: positions),
      );
    },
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
  Color Function(int)? couleurDe,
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
                    border: _bordureNumero(
                        i < nums.length ? nums[i] : null, couleurDe),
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

// Bulle de l'heure de fin du rafraîchissement de dernière minute, même dessin que la bulle 45 mn
Widget _bulleHeure(DateTime d) {
  return Container(
    width: 48,
    height: 48,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: const Color(0xFF333333),
      border: Border.all(color: AppColors.bordure),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${d.hour}h',
          style: const TextStyle(
              color: AppColors.texte,
              fontWeight: FontWeight.bold,
              fontSize: 13,
              height: 1.0),
        ),
        Text(
          d.minute.toString().padLeft(2, '0'),
          style: const TextStyle(
              color: AppColors.texteSecondaire,
              fontWeight: FontWeight.bold,
              fontSize: 12,
              height: 1.0),
        ),
      ],
    ),
  );
}
