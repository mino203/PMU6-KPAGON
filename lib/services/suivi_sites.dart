import 'package:flutter/foundation.dart';
import '../models/affichage_site.dart';
import '../models/site.dart';
import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';
import 'points_sites.dart';

const int nombreNumeros = 6;

const int nombreNumerosMini = 4;

const int lotTaille = 4;

const int nombreSitesSynthese = 3;

const List<int> _sequenceRejetee = [1, 2, 3, 4, 5, 6, 7];

List<int> _utile(List<int> numeros) {
  if (numeros.length < _sequenceRejetee.length) return numeros;
  for (int i = 0; i < _sequenceRejetee.length; i++) {
    if (numeros[i] != _sequenceRejetee[i]) return numeros;
  }
  return const [];
}

int numeroCourseVigueur(InfosJour i) {
  final InfoCourse? c1 = i.course1;
  final InfoCourse? c2 = i.course2;
  if (c1 != null && !c1.terminee) return 1;
  if (c2 != null) return 2;
  return 1;
}

class _EtatLecture {
  EtatSite etat = EtatSite.inaccessible;
  bool lu = false;
  bool enCours = false;
  List<int> c1 = const [];
  List<int> c2 = const [];
  String ref1 = '';
  String ref2 = '';
  DateTime? heure;
}

class CompteursSite {
  const CompteursSite(this.couches, this.reponses);
  final int couches;
  final int reponses;
}

class SuiviSites extends ChangeNotifier {
  SuiviSites(this.lecteurs, this.adresseDe) {
    for (final LecteurPronostic l in lecteurs) {
      _etats[l.nomSite] = _EtatLecture();
    }
  }

  final List<LecteurPronostic> lecteurs;
  final String Function(String nomSite) adresseDe;
  final Map<String, _EtatLecture> _etats = {};
  bool _enCours = false;
  bool _arrete = false;
  String _statut = '';

  void Function()? surLecture;

  int get total => _etats.length;

  String get statut => _statut;

  EtatSite? etat(String nomSite) => _etats[nomSite]?.etat;

  CompteursSite compteursDe(String nomSite) {
    if (!_etats.containsKey(nomSite)) return const CompteursSite(0, 0);
    return CompteursSite(
      PointsSites.instance.couches(nomSite),
      PointsSites.instance.reponses(nomSite),
    );
  }

  List<int> _liste(_EtatLecture e, int n) => n == 1 ? e.c1 : e.c2;

  List<int> _meilleur(List<int> actuel, List<int> nouveau) {
    if (actuel.isEmpty) return nouveau;
    if (nouveau.length > actuel.length) return nouveau;
    if (nouveau.length == actuel.length && !_memesNumeros(actuel, nouveau)) {
      return nouveau;
    }
    return actuel;
  }

  bool _memesNumeros(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  int complets(int n) =>
      _etats.values.where((e) => _liste(e, n).length >= nombreNumeros).length;

  // Les 3 meilleurs sites qui ont répondu, classés par points puis par ordre de déclaration.
  List<MapEntry<String, _EtatLecture>> _participants(int n) {
    final List<MapEntry<String, _EtatLecture>> repondus = _etats.entries
        .where((e) => _liste(e.value, n).length >= nombreNumerosMini)
        .toList();

    final Map<String, int> ordre = {
      for (int i = 0; i < lecteurs.length; i++) lecteurs[i].nomSite: i,
    };

    repondus.sort((a, b) {
      // Les sites de la synthèse qui ont répondu passent avant les remplaçants
      final bool retenuA = PointsSites.instance.estRetenu(a.key);
      final bool retenuB = PointsSites.instance.estRetenu(b.key);
      if (retenuA != retenuB) return retenuB ? 1 : -1;
      final int parPoints = PointsSites.instance
          .points(b.key)
          .compareTo(PointsSites.instance.points(a.key));
      if (parPoints != 0) return parPoints;
      return (ordre[a.key] ?? 0).compareTo(ordre[b.key] ?? 0);
    });

    return repondus.take(nombreSitesSynthese).toList();
  }

  Map<int, int> comptes(int n) {
    final Map<int, int> resultat = {};
    for (final _EtatLecture e in _etats.values) {
      for (final int num in _liste(e, n)) {
        resultat[num] = (resultat[num] ?? 0) + 1;
      }
    }
    return resultat;
  }

  Map<int, int> comptesSynthese(int n) {
    final Map<int, int> resultat = {};
    for (final MapEntry<String, _EtatLecture> e in _participants(n)) {
      for (final int num in _liste(e.value, n)) {
        resultat[num] = (resultat[num] ?? 0) + 1;
      }
    }
    return resultat;
  }

  List<int> horsOvales(int n, Set<int> exclus) {
    final Map<int, int> c = comptesSynthese(n);
    final Map<int, int> s = scores(n);
    final List<int> liste = c.keys
        .where((num) => c[num]! >= 2 && !exclus.contains(num))
        .toList()
      ..sort((a, b) {
        final int parCompte = c[b]!.compareTo(c[a]!);
        if (parCompte != 0) return parCompte;
        final int parScore = (s[b] ?? 0).compareTo(s[a] ?? 0);
        if (parScore != 0) return parScore;
        return a.compareTo(b);
      });
    return liste;
  }

  Map<int, int> rangs(int n) {
    final Map<int, int> resultat = {};
    for (final MapEntry<String, _EtatLecture> e in _participants(n)) {
      final List<int> liste = _liste(e.value, n);
      final int m = liste.length < nombreNumeros ? liste.length : nombreNumeros;
      for (int i = 0; i < m; i++) {
        resultat[liste[i]] = (resultat[liste[i]] ?? 0) + i + 1;
      }
    }
    return resultat;
  }

  Map<int, int> scores(int n) {
    final Map<int, int> resultat = {};
    for (final MapEntry<String, _EtatLecture> e in _participants(n)) {
      final List<int> liste = _liste(e.value, n);
      final int m = liste.length < nombreNumeros ? liste.length : nombreNumeros;
      for (int i = 0; i < m; i++) {
        resultat[liste[i]] =
            (resultat[liste[i]] ?? 0) + (nombreNumeros - i);
      }
    }
    return resultat;
  }

  List<int> classement(int n) {
    final Map<int, int> s = scores(n);
    final Map<int, int> c = comptes(n);
    return s.keys.toList()
      ..sort((a, b) {
        final int parScore = s[b]!.compareTo(s[a]!);
        if (parScore != 0) return parScore;
        final int parCompte = c[b]!.compareTo(c[a]!);
        if (parCompte != 0) return parCompte;
        return a.compareTo(b);
      });
  }

  // Numéros classés du plus cité au moins cité (sites de synthèse),
  // à égalité : meilleur score, puis plus petit numéro
  List<int> classementCitations(int n) {
    final Map<int, int> c = comptesSynthese(n);
    final Map<int, int> s = scores(n);
    return c.keys.toList()
      ..sort((a, b) {
        final int parCompte = c[b]!.compareTo(c[a]!);
        if (parCompte != 0) return parCompte;
        final int parScore = (s[b] ?? 0).compareTo(s[a] ?? 0);
        if (parScore != 0) return parScore;
        return a.compareTo(b);
      });
  }

  List<int> topSynthese(int n) => classement(n).take(6).toList();

  String? syntheseProvisoire(int n) {
    if (_participants(n).isEmpty) return null;
    final List<int> ordre = classement(n);
    return 'Provisoire : ${ordre.take(6).join(' · ')}';
  }

  String _etiquette(String ref, String repli) {
    if (ref.isEmpty) return repli;
    return ref.replaceFirstMapped(
      RegExp(r'^(R\d+)(C\d+)$'),
      (m) => '${m[1]} ${m[2]}',
    );
  }

  AffichageSite? affichage(Site site) {
    final _EtatLecture? e = _etats[site.nom];
    if (e == null) return null;
    if (e.enCours) return const AffichageSite(['Lecture en cours…']);
    if (!e.lu) return const AffichageSite(['En attente de lecture']);
    if (e.etat == EtatSite.inaccessible) {
      return AffichageSite(['Pas pu obtenir de résultat'], _heure(e.heure));
    }
    final List<String> lignes = [
      if (e.ref1.isNotEmpty || e.c1.isNotEmpty)
        _ligne(_etiquette(e.ref1, 'Course 1'), e.c1),
      if (e.ref2.isNotEmpty || e.c2.isNotEmpty)
        _ligne(_etiquette(e.ref2, 'Course 2'), e.c2),
    ];
    return AffichageSite(
      lignes.isEmpty ? [_ligne('Course 1', e.c1)] : lignes,
      _heure(e.heure),
    );
  }

  String _ligne(String nom, List<int> numeros) {
    return numeros.isEmpty
        ? '$nom : pas de résultat'
        : '$nom : ${numeros.join(' · ')}';
  }

  String? _heure(DateTime? d) {
    if (d == null) return null;
    return 'lu à ${d.hour}h${deux(d.minute)}';
  }

  void _alignerReferences(InfosJour infos) {
    final String r1 = infos.course1?.reference ?? '';
    final String r2 = infos.course2?.reference ?? '';
    for (final _EtatLecture e in _etats.values) {
      if (r1.isNotEmpty && e.ref1 != r1) {
        e.c1 = const [];
        e.ref1 = r1;
      }
      if (r2.isNotEmpty && e.ref2 != r2) {
        e.c2 = const [];
        e.ref2 = r2;
      }
    }
  }

  // Ancienne règle (plus utilisée) : efface les lectures à chaque synthèse
  void _viderLectures() {
    for (final _EtatLecture e in _etats.values) {
      e.c1 = const [];
      e.c2 = const [];
    }
  }

  // Reprend les lectures déjà enregistrées pour la course en cours
  // (après une coupure, un redémarrage ou entre deux synthèses)
  void _restaurerLectures(InfosJour infos) {
    final int n = numeroCourseVigueur(infos);
    final String r1 = infos.course1?.reference ?? '';
    final String r2 = infos.course2?.reference ?? '';
    for (final MapEntry<String, _EtatLecture> entree in _etats.entries) {
      final String site = entree.key;
      final _EtatLecture e = entree.value;
      if (r1.isNotEmpty) {
        final List<int>? l1 = PointsSites.instance.lectureDu(r1, site);
        if (l1 != null) e.c1 = _meilleur(e.c1, l1);
      }
      if (r2.isNotEmpty) {
        final List<int>? l2 = PointsSites.instance.lectureDu(r2, site);
        if (l2 != null) e.c2 = _meilleur(e.c2, l2);
      }
      if (e.c1.isNotEmpty || e.c2.isNotEmpty) {
        e.lu = true;
        e.etat = _liste(e, n).length >= nombreNumeros
            ? EtatSite.accessibleAvecPronostic
            : EtatSite.accessibleSansPronostic;
      }
    }
  }
      // periode : 'H2-L10', 'H2-L5' pour la sollicitation H2 ; autre valeur sinon.
  Future<void> lancer(InfosJour infos, {String periode = ''}) async {
    if (_enCours) return;
    _enCours = true;
    final DateTime date = DateTime.now();
    final int n = numeroCourseVigueur(infos);

    try {
      _alignerReferences(infos);
      _restaurerLectures(infos);
      for (int k = 0; k < lecteurs.length && !_arrete; k += lotTaille) {
        final List<LecteurPronostic> lot =
            lecteurs.skip(k).take(lotTaille).toList();
        _statut =
            'Lecture · ${lot.length} sites en cours · ${complets(n)} sur $total complets';
        _prevenir();
        await Future.wait(
            lot.map((l) => _lireUn(l, infos, date, periode)));
      }
    } finally {
      _enCours = false;
    }
    if (!_arrete) {
      _statut = 'Lecture terminée · ${complets(n)} sur $total complets';
      _prevenir();
    }
  }

  Future<void> relireSeuls(InfosJour infos, Set<String> noms,
      {String periode = ''}) async {
    final List<LecteurPronostic> cibles =
        lecteurs.where((l) => noms.contains(l.nomSite)).toList();
    if (cibles.isEmpty) return;
    final DateTime date = DateTime.now();
    _alignerReferences(infos);
    _restaurerLectures(infos);
    await Future.wait(
        cibles.map((l) => _lireUn(l, infos, date, periode)));
    _prevenir();
  }
    // La sollicitation (couches) reste limitée à la fenêtre H2 ; la connexion
  // (réponse) est comptée à chaque lecture réussie, quelle que soit la période.
  Future<void> _constater(String ref, String site, List<int> nums,
      {required bool doublon,
      required String periode,
      required bool sollicite}) async {
    if (sollicite) {
      await PointsSites.instance.enregistrerSollicitation(ref, site);
    }
    if (!doublon && nums.length >= nombreNumerosMini) {
      await PointsSites.instance
          .enregistrerConnexion(ref, site, nums.length, periode);
    }
  }

  Future<bool> _lireUn(LecteurPronostic l, InfosJour infos, DateTime date,
      String periode) async {
    if (PointsSites.instance.misDeCote(l.nomSite)) return true;

    final _EtatLecture e = _etats[l.nomSite]!;
    final InfoCourse? c1 = infos.course1;
    final InfoCourse? c2 = infos.course2;
    final bool lire1 = c1 != null && !c1.terminee;
    final bool lire2 = c2 != null && !c2.terminee;
    if (!lire1 && !lire2) return true;

    // Course déjà complète pour ce site : pas de nouvelle interrogation,
    // sauf rafraîchissement manuel
    final bool manuel = periode == 'MANUEL';
    final bool relire1 = lire1 && (manuel || e.c1.length < nombreNumeros);
    final bool relire2 = lire2 && (manuel || e.c2.length < nombreNumeros);
    if (!relire1 && !relire2) return true;

    final String adresse = adresseDe(l.nomSite);
    final EtatSite avant = e.etat;
    e.enCours = true;
    e.etat = EtatSite.inconnu;
    _prevenir();

    final bool h2 = periode.startsWith('H2');
    final int vig = numeroCourseVigueur(infos);

    bool complet = true;
    try {
      final List<ResultatCourse> resultats = [];
      List<int> numerosC1 = e.c1;
      if (relire1) {
        final ResultatCourse r = await l.lire(c1, date, adresse);
        resultats.add(r);
        numerosC1 = r.numeros;
        await _constater(c1.reference, l.nomSite, r.numeros,
            doublon: false, periode: periode, sollicite: h2 && vig == 1);
        if (r.numeros.length >= nombreNumerosMini) {
          e.c1 = _meilleur(e.c1, r.numeros);
          await PointsSites.instance
              .enregistrerLecture(c1.reference, l.nomSite, e.c1);
        }
        if (r.numeros.length >= nombreNumeros) {
          PointsSites.instance
              .enregistrerProno(c1.reference, l.nomSite, r.numeros);
        } else {
          complet = false;
        }
      }
      if (relire2) {
        final ResultatCourse r = await l.lire(c2, date, adresse);
        resultats.add(r);
        final bool doublon = _memesNumeros(numerosC1, r.numeros);
        await _constater(c2.reference, l.nomSite, r.numeros,
            doublon: doublon, periode: periode, sollicite: h2 && vig == 2);
        if (doublon) {
          complet = false;
        } else {
          if (r.numeros.length >= nombreNumerosMini) {
            e.c2 = _meilleur(e.c2, r.numeros);
            await PointsSites.instance
                .enregistrerLecture(c2.reference, l.nomSite, e.c2);
          }
          if (r.numeros.length >= nombreNumeros) {
            PointsSites.instance
                .enregistrerProno(c2.reference, l.nomSite, r.numeros);
          } else {
            complet = false;
          }
        }
      }

      e.etat = _etatFinal(e, numeroCourseVigueur(infos), resultats);
      if (resultats.any((r) => r.etat != EtatSite.inaccessible)) {
        e.heure = DateTime.now();
      }
    } catch (_) {
      e.etat = avant == EtatSite.inconnu ? EtatSite.inaccessible : avant;
      complet = false;
    }

    e.lu = true;
    e.enCours = false;
    _prevenir();
    surLecture?.call();
    return complet;
  }

  EtatSite _etatFinal(
      _EtatLecture e, int n, List<ResultatCourse> resultats) {
    if (resultats.isEmpty) return EtatSite.accessibleSansPronostic;
    if (resultats.every((r) => r.etat == EtatSite.inaccessible)) {
      return EtatSite.inaccessible;
    }
    final bool vigueurOk = _liste(e, n).length >= nombreNumeros;
    return vigueurOk
        ? EtatSite.accessibleAvecPronostic
        : EtatSite.accessibleSansPronostic;
  }

  void _prevenir() {
    if (!_arrete) notifyListeners();
  }

  @override
  void dispose() {
    _arrete = true;
    super.dispose();
  }
}
