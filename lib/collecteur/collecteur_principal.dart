import 'dart:async';
import 'dart:convert';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/site.dart';
import '../services/lecteur_pronostic.dart';
import '../services/lecteur_site.dart';
import 'cible_lonaci.dart';
import 'extracteur_intelligent.dart';
import 'localisateur_url.dart';

class CollecteurPrincipal implements LecteurPronostic {
  CollecteurPrincipal(this._nomSite, {this.categorie = Categorie.presse});

  final String _nomSite;
  final Categorie categorie;

  static const String _googleApiKey = 'AIzaSyDulc0MlG0Wq2nY1nwkRi41Nh82m3HelJQ';
  static const String _googleCx = 'f1499834b9c6d48b7';
  static const int _seuilEcart = 5;
  static const int _dureeMemoireJours = 30;
  static const int _echecsMaxAdresse = 3;
  static const int _liensMaxParSource = 5;
  static const String _cleEtat = 'collecteur_etat_v2';
  static const Set<String> _sitesProteges = {'Equidia'};

  static const String _userAgentDesktop =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  static Future<void> _fileAttenteWebView = Future<void>.value();

  static String _jourCourant = '';

  static final Map<String, List<String>> _adressesParSite = {};
  static final Map<String, String> _dateAdresses = {};
  static final Map<String, int> _echecsAdresse = {};

  static final Map<String, int> _echecsParSite = {};
  static final Map<String, String> _dernierJourEchec = {};
  static bool _etatCharge = false;

  @override
  String get nomSite => _nomSite;

  static bool estEcarte(String nomSite) =>
      (_echecsParSite[nomSite] ?? 0) >= _seuilEcart;

  static Future<void> reactiver(String nomSite) async {
    _echecsParSite.remove(nomSite);
    _dernierJourEchec.remove(nomSite);
    await _sauverEtat();
  }

  static const String _cleAdresseLonaci = 'adresse_lonaci_v1';

  // Adresse de la page LONACI trouvée par Google. Une seule recherche par jour,
  // puis mémorisée toute la journée pour économiser le quota de l'API
  static Future<String?> adresseLonaciDuJour() async {
    final String jour = _jourDe(DateTime.now());
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? brut = prefs.getString(_cleAdresseLonaci);
      if (brut != null) {
        final Map<String, dynamic> m = jsonDecode(brut) as Map<String, dynamic>;
        if (m['jour'] == jour) {
          final String url = m['url'] as String? ?? '';
          // Recherche déjà faite aujourd'hui : on ne la refait pas
          return url.isEmpty ? null : url;
        }
      }

      final Uri uri = Uri.https('www.googleapis.com', '/customsearch/v1', {
        'key': _googleApiKey,
        'cx': _googleCx,
        'q': 'lonacionline pmu courses du jour',
        'num': '8',
        'lr': 'lang_fr',
      });
      final http.Response res =
          await http.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;

      final Map<String, dynamic> data =
          jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final List<dynamic> items = (data['items'] as List<dynamic>?) ?? const [];
      String trouvee = '';
      for (final dynamic item in items) {
        if (item is! Map) continue;
        final String lien = (item['link'] ?? '').toString();
        if (lien.contains('lonacionline')) {
          trouvee = lien;
          break;
        }
      }
      await prefs.setString(
        _cleAdresseLonaci,
        jsonEncode({'jour': jour, 'url': trouvee}),
      );
      return trouvee.isEmpty ? null : trouvee;
    } catch (_) {
      // Erreur réseau : pas de mémorisation, on réessaiera plus tard
      return null;
    }
  }

  static String _jourDe(DateTime d) =>
      '${d.year}-${deux(d.month)}-${deux(d.day)}';

  // Lit une date « année-mois-jour », avec ou sans zéro devant
  static DateTime? _lireJour(String texte) {
    final List<String> p = texte.split('-');
    if (p.length != 3) return null;
    final int? a = int.tryParse(p[0]);
    final int? m = int.tryParse(p[1]);
    final int? j = int.tryParse(p[2]);
    if (a == null || m == null || j == null) return null;
    return DateTime(a, m, j);
  }

  static Future<void> _chargerEtat() async {
    if (_etatCharge) return;
    _etatCharge = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? brut = prefs.getString(_cleEtat);
      if (brut == null) return;
      final Map<String, dynamic> m = jsonDecode(brut) as Map<String, dynamic>;

      final Map<String, dynamic> e =
          Map<String, dynamic>.from(m['echecs'] as Map? ?? {});
      e.forEach((k, v) => _echecsParSite[k] = (v as num).toInt());

      final Map<String, dynamic> j =
          Map<String, dynamic>.from(m['jours'] as Map? ?? {});
      j.forEach((k, v) => _dernierJourEchec[k] = v as String);

      final Map<String, dynamic> a =
          Map<String, dynamic>.from(m['adresses'] as Map? ?? {});
      a.forEach((k, v) {
        _adressesParSite[k] = List<String>.from(v as List);
      });

      final Map<String, dynamic> d =
          Map<String, dynamic>.from(m['datesAdresses'] as Map? ?? {});
      d.forEach((k, v) => _dateAdresses[k] = v as String);

      final Map<String, dynamic> ea =
          Map<String, dynamic>.from(m['echecsAdresse'] as Map? ?? {});
      ea.forEach((k, v) => _echecsAdresse[k] = (v as num).toInt());

      _jourCourant = m['jourGoogle'] as String? ?? '';
    } catch (_) {}
  }

  static Future<void> _sauverEtat() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cleEtat,
        jsonEncode({
          'echecs': _echecsParSite,
          'jours': _dernierJourEchec,
          'adresses': _adressesParSite,
          'datesAdresses': _dateAdresses,
          'echecsAdresse': _echecsAdresse,
          'jourGoogle': _jourCourant,
        }),
      );
    } catch (_) {}
  }

  // Ne supprime une adresse que si sa date est lisible et a plus de 30 jours.
  // Une date illisible est remise à aujourd'hui, pour ne pas perdre l'adresse.
  static void _nettoyerAdresses(DateTime date) {
    final DateTime limite =
        date.subtract(const Duration(days: _dureeMemoireJours));
    final List<String> vieilles = [];
    for (final MapEntry<String, String> e
        in List<MapEntry<String, String>>.of(_dateAdresses.entries)) {
      final DateTime? d = _lireJour(e.value);
      if (d == null) {
        _dateAdresses[e.key] = _jourDe(date);
      } else if (d.isBefore(limite)) {
        vieilles.add(e.key);
      }
    }
    for (final String k in vieilles) {
      _dateAdresses.remove(k);
      _adressesParSite.remove(k);
    }
  }

  static void _verifierJour(DateTime date) {
    _jourCourant = _jourDe(date);
  }

  @override
  Future<ResultatCourse> lire(
    InfoCourse course,
    DateTime date,
    String adresse,
  ) async {
    try {
      return await _executerLecture(course, date, adresse);
    } catch (_) {
      return const ResultatCourse(EtatSite.inaccessible);
    }
  }

  Future<ResultatCourse> _executerLecture(
    InfoCourse course,
    DateTime date,
    String adresse,
  ) async {
    await _chargerEtat();
    final bool protege = _sitesProteges.contains(_nomSite);

    final ResultatCourse r = await _lectureBrute(course, date, adresse);

    if (r.numeros.length >= 6) {
      _echecsParSite.remove(_nomSite);
      _dernierJourEchec.remove(_nomSite);
    } else if (!protege) {
      await _compterEchec(date);
    }
    await _sauverEtat();
    return r;
  }

  Future<void> _compterEchec(DateTime date) async {
    final String jour = _jourDe(date);
    if (_dernierJourEchec[_nomSite] == jour) return;
    _dernierJourEchec[_nomSite] = jour;
    _echecsParSite[_nomSite] = (_echecsParSite[_nomSite] ?? 0) + 1;
  }

  // Reconnaît R1C2, R01C02, R1 C 2, R1-C2, R1.C2, R1/C2, R 1 C 2…
  // ou, à défaut, le nom du prix (par exemple « Prix du Mont Saint-Michel »),
  // car certains sites ne donnent pas la référence R-C.
  static bool _contientReference(String texte, CibleLonaci cible) {
    final RegExp motif = RegExp(
      r'(?<![a-z0-9])r\s*0*' +
          cible.reunion.toString() +
          r'\s*[-._:/]?\s*c\s*0*' +
          cible.course.toString() +
          r'(?![0-9])',
      caseSensitive: false,
    );
    if (motif.hasMatch(texte)) return true;
    final String nom = cible.nomPrix.trim().toLowerCase();
    return nom.isNotEmpty && texte.toLowerCase().contains(nom);
  }

  // Ordre de lecture : 1. adresses mémorisées (navigateur interne),
  // 2. DuckDuckGo (navigateur interne), 3. accès directs (navigateur interne),
  // 4. API Google, uniquement si aucune étape précédente n'a donné de résultat.
  Future<ResultatCourse> _lectureBrute(
    InfoCourse course,
    DateTime date,
    String adresse,
  ) async {
    _verifierJour(date);

    final CibleLonaci cible = CibleLonaci.depuisCourse(course, date);
    final bool modeCotes = categorie == Categorie.cotes;
    final String domaine = LocalisateurUrl.domaineDe(adresse);
    final String cleSite = '$_nomSite|$domaine';

    final Set<String> dejaVues = {};
    bool auMoinsUnePageAccessible = false;
    bool adresseMemoriseeRepond = false;
    List<int> meilleurPartiel = const [];

    // 1. Navigateur interne : adresses déjà trouvées pour ce site, sans recherche
    final List<String> connues =
        List<String>.from(_adressesParSite[cleSite] ?? const []);
    for (final String url in connues) {
      if (!dejaVues.add(url)) continue;
      final _ContenuPage? page = await _chargerEnFile(url);
      if (page == null) {
        _compterEchecAdresse(cleSite, url, date);
        continue;
      }
      auMoinsUnePageAccessible = true;
      if (!_contientReference(page.texte + page.html, cible)) {
        _compterEchecAdresse(cleSite, url, date);
        continue;
      }
      adresseMemoriseeRepond = true;
      _echecsAdresse.remove(url);
      final List<int> nums = ExtracteurIntelligent.extraire(
        page.texte,
        page.html,
        cible,
        modeCotes: modeCotes,
      );
      if (nums.length >= 6) {
        return ResultatCourse.numeros(
          EtatSite.accessibleAvecPronostic,
          nums.take(8).toList(),
        );
      }
      if (nums.length > meilleurPartiel.length) meilleurPartiel = nums;
    }

    // 2. DuckDuckGo (navigateur interne) : seulement si aucune adresse mémorisée ne répond
    final List<String> ddg = adresseMemoriseeRepond
        ? const []
        : LocalisateurUrl.candidatsSecoursDuckDuckGo(adresse, cible,
            categorie: categorie);
    for (final String urlDdg in ddg) {
      if (!dejaVues.add(urlDdg)) continue;
      final _ContenuPage? page = await _chargerEnFile(urlDdg);
      if (page == null) continue;
      auMoinsUnePageAccessible = true;
      final List<String> liens = _liensDuckDuckGo(page.html, domaine);
      for (final String url in liens) {
        if (!dejaVues.add(url)) continue;
        final _ContenuPage? pageSite = await _chargerEnFile(url);
        if (pageSite == null) continue;
        if (!_contientReference(pageSite.texte + pageSite.html, cible)) {
          continue;
        }
        _memoriserAdresse(cleSite, url, date);
        final List<int> nums = ExtracteurIntelligent.extraire(
          pageSite.texte,
          pageSite.html,
          cible,
          modeCotes: modeCotes,
        );
        if (nums.length >= 6) {
          return ResultatCourse.numeros(
            EtatSite.accessibleAvecPronostic,
            nums.take(8).toList(),
          );
        }
        if (nums.length > meilleurPartiel.length) meilleurPartiel = nums;
      }
    }

    // 3. Accès directs connus (navigateur interne, sans requête Google)
    for (final String url
        in LocalisateurUrl.candidatsDirects(_nomSite, adresse, cible)) {
      if (!dejaVues.add(url)) continue;
      final _ContenuPage? page = await _chargerEnFile(url);
      if (page == null) continue;
      auMoinsUnePageAccessible = true;
      final List<int> nums = ExtracteurIntelligent.extraire(
        page.texte,
        page.html,
        cible,
        modeCotes: modeCotes,
      );
      if (nums.length >= 6) {
        _memoriserAdresse(cleSite, url, date);
        return ResultatCourse.numeros(
          EtatSite.accessibleAvecPronostic,
          nums.take(8).toList(),
        );
      }
      if (nums.length > meilleurPartiel.length) meilleurPartiel = nums;
    }

    // 4. API Google : dernier recours, seulement si aucune adresse mémorisée ne répond
    final List<String> requetes = adresseMemoriseeRepond
        ? const []
        : LocalisateurUrl.requetesGoogle(
            _nomSite,
            adresse,
            cible,
            categorie: categorie,
          );

    for (final String q in requetes) {
      final _ReponseGoogle rep =
          await _interrogerGoogle(q, domaine, cible, modeCotes);

      if (rep.numerosDirects.length >= 6) {
        return ResultatCourse.numeros(
          EtatSite.accessibleAvecPronostic,
          rep.numerosDirects.take(8).toList(),
        );
      }
      if (rep.numerosDirects.length > meilleurPartiel.length) {
        meilleurPartiel = rep.numerosDirects;
      }

      for (final String url in rep.liens) {
        if (!dejaVues.add(url)) continue;
        final _ContenuPage? page = await _chargerEnFile(url);
        if (page == null) continue;
        auMoinsUnePageAccessible = true;
        if (!_contientReference(page.texte + page.html, cible)) continue;
        _memoriserAdresse(cleSite, url, date);
        final List<int> nums = ExtracteurIntelligent.extraire(
          page.texte,
          page.html,
          cible,
          modeCotes: modeCotes,
        );
        if (nums.length >= 6) {
          return ResultatCourse.numeros(
            EtatSite.accessibleAvecPronostic,
            nums.take(8).toList(),
          );
        }
        if (nums.length > meilleurPartiel.length) meilleurPartiel = nums;
      }
    }

    if (meilleurPartiel.length >= 3) {
      return ResultatCourse.numeros(
        EtatSite.accessibleAvecPronostic,
        meilleurPartiel,
      );
    }

    return ResultatCourse(
      auMoinsUnePageAccessible
          ? EtatSite.accessibleSansPronostic
          : EtatSite.inaccessible,
    );
  }
    // Un échec d'une adresse mémorisée : au 3e échec, elle est retirée de la mémoire
  void _compterEchecAdresse(String cleSite, String url, DateTime date) {
    final int n = (_echecsAdresse[url] ?? 0) + 1;
    if (n >= _echecsMaxAdresse) {
      _echecsAdresse.remove(url);
      _adressesParSite[cleSite]?.remove(url);
    } else {
      _echecsAdresse[url] = n;
    }
  }

  // Liens du domaine du site présents dans la page de résultats DuckDuckGo
  static List<String> _liensDuckDuckGo(String html, String domaine) {
    final List<String> liens = [];
    if (domaine.isEmpty) return liens;
    final RegExp balise = RegExp(r'<a\b([^>]*)>', caseSensitive: false);
    final RegExp href = RegExp(r'href="([^"]+)"');
    for (final RegExpMatch m in balise.allMatches(html)) {
      final String attributs = m.group(1)!;
      if (!attributs.contains('result__a')) continue;
      final RegExpMatch? h = href.firstMatch(attributs);
      if (h == null) continue;
      final String lien =
          _lienReel(h.group(1)!.replaceAll('&amp;', '&'));
      if (lien.isEmpty) continue;
      final String hote = (Uri.tryParse(lien)?.host ?? '')
          .toLowerCase()
          .replaceFirst(RegExp(r'^www\.'), '');
      if (hote.contains(domaine) && !liens.contains(lien)) {
        liens.add(lien);
      }
      if (liens.length >= _liensMaxParSource) break;
    }
    return liens;
  }

  static String _lienReel(String href) {
    try {
      final RegExpMatch? u = RegExp(r'uddg=([^&]+)').firstMatch(href);
      final String brut =
          u != null ? Uri.decodeComponent(u.group(1)!) : href;
      final String complet = brut.startsWith('//') ? 'https:$brut' : brut;
      return complet.startsWith('http') ? complet : '';
    } catch (_) {
      return '';
    }
  }

  static void _memoriserAdresse(String cleSite, String url, DateTime date) {
    _nettoyerAdresses(date);
    final List<String> liste =
        _adressesParSite.putIfAbsent(cleSite, () => []);
    if (!liste.contains(url) && liste.length < 4) {
      liste.add(url);
    }
    _dateAdresses[cleSite] = _jourDe(date);
  }

  // Requête Google, sans quota ni délai entre deux requêtes identiques
  Future<_ReponseGoogle> _interrogerGoogle(
    String requete,
    String domaine,
    CibleLonaci cible,
    bool modeCotes,
  ) async {
    try {
      final Uri uri = Uri.https('www.googleapis.com', '/customsearch/v1', {
        'key': _googleApiKey,
        'cx': _googleCx,
        'q': requete,
        'num': '8',
        'lr': 'lang_fr',
      });

      final http.Response res =
          await http.get(uri).timeout(const Duration(seconds: 12));

      if (res.statusCode != 200) {
        return const _ReponseGoogle(liens: [], numerosDirects: []);
      }

      final Map<String, dynamic> data =
          jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final List<dynamic> items = (data['items'] as List<dynamic>?) ?? const [];

      final List<String> liens = [];
      final StringBuffer texteSnippets = StringBuffer();

      for (final dynamic item in items) {
        if (item is! Map<String, dynamic>) continue;
        final String lien = (item['link'] ?? '').toString();
        final String titre = (item['title'] ?? '').toString();
        final String snippet = (item['snippet'] ?? '').toString();

        if (lien.isNotEmpty && (domaine.isEmpty || lien.contains(domaine))) {
          if (!liens.contains(lien) && liens.length < _liensMaxParSource) {
            liens.add(lien);
          }
          texteSnippets.writeln(titre);
          texteSnippets.writeln(snippet);
        }
      }

      final List<int> numerosDirects = ExtracteurIntelligent.extraire(
        texteSnippets.toString(),
        '',
        cible,
        modeCotes: modeCotes,
      );

      return _ReponseGoogle(liens: liens, numerosDirects: numerosDirects);
    } catch (_) {
      return const _ReponseGoogle(liens: [], numerosDirects: []);
    }
  }

  Future<_ContenuPage?> _chargerEnFile(String url) {
    final Completer<_ContenuPage?> completer = Completer<_ContenuPage?>();
    _fileAttenteWebView = _fileAttenteWebView.then((_) async {
      try {
        final _ContenuPage? res = await _chargerViaWebView(url);
        if (!completer.isCompleted) completer.complete(res);
      } catch (_) {
        if (!completer.isCompleted) completer.complete(null);
      }
    });
    return completer.future;
  }

  Future<_ContenuPage?> _chargerViaWebView(String url) async {
    final Completer<_ContenuPage?> completer = Completer<_ContenuPage?>();
    HeadlessInAppWebView? headless;

    try {
      headless = HeadlessInAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(url)),
        initialSettings: InAppWebViewSettings(
          userAgent: _userAgentDesktop,
          javaScriptEnabled: true,
          loadsImagesAutomatically: false,
          blockNetworkImage: true,
          cacheEnabled: true,
        ),
        onLoadStop: (controller, loadedUrl) async {
          try {
            await Future<void>.delayed(const Duration(milliseconds: 1200));
            final dynamic rawTexte = await controller.evaluateJavascript(
              source: 'document.body ? document.body.innerText : ""',
            );
            final dynamic rawHtml = await controller.evaluateJavascript(
              source:
                  'document.documentElement ? document.documentElement.outerHTML : ""',
            );
            final String texte = rawTexte?.toString() ?? '';
            final String html = rawHtml?.toString() ?? '';
            if (!completer.isCompleted) {
              completer.complete(
                texte.isEmpty && html.isEmpty
                    ? null
                    : _ContenuPage(texte: texte, html: html),
              );
            }
          } catch (_) {
            if (!completer.isCompleted) completer.complete(null);
          }
        },
        onReceivedError: (controller, request, error) {
          if (request.isForMainFrame ?? true) {
            if (!completer.isCompleted) completer.complete(null);
          }
        },
      );

      await headless.run();
      return await completer.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () => null,
      );
    } catch (_) {
      return null;
    } finally {
      try {
        await headless?.dispose();
      } catch (_) {}
    }
  }
}

class _ReponseGoogle {
  const _ReponseGoogle({
    required this.liens,
    required this.numerosDirects,
  });

  final List<String> liens;
  final List<int> numerosDirects;
}

class _ContenuPage {
  const _ContenuPage({
    required this.texte,
    required this.html,
  });

  final String texte;
  final String html;
}
