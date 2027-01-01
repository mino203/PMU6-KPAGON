import 'dart:async';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'lecteur_site.dart';

class LecteurLonacionline implements LecteurSite {
  static const String _adresseDefaut = 'https://pmu.lonacionline.ci/mobile/#/home';

  LecteurLonacionline({String? adresse}) : _adresse = adresse ?? _adresseDefaut;

  // Page lue : la page LONACI par défaut, ou une adresse trouvée par Google
  final String _adresse;

  static final RegExp _motifArrivee =
      RegExp(r'fin\s+de\s+course|arriv', caseSensitive: false);

  static final RegExp _motifExclu =
      RegExp(r'non\s*partant|disqualif', caseSensitive: false);

  static final RegExp _motifNumeros =
      RegExp(r'\d{1,2}\s*-\s*\d{1,2}\s*-\s*\d{1,2}');

  @override
  String get nom => 'lonacionline.ci';

  @override
  Future<InfosJour> lire() async {
    try {
      return await _lireUneFois();
    } catch (_) {
      // Nouvel essai unique si la page n'a pas été prête à temps (connexion faible)
      await Future<void>.delayed(const Duration(seconds: 20));
      return _lireUneFois();
    }
  }

  Future<InfosJour> _lireUneFois() async {
    final Completer<String> resultat = Completer<String>();
    Timer? minuteur;
    bool demarre = false;
    String dernier = '';

    final HeadlessInAppWebView navigateur = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(_adresse)),
      initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
      onLoadStop: (controleur, url) {
        if (demarre) return;
        demarre = true;
        int essais = 0;
        minuteur = Timer.periodic(const Duration(seconds: 1), (t) async {
          essais++;
          try {
            final dynamic brut = await controleur.evaluateJavascript(
              source: 'document.body ? document.body.innerText : ""',
            );
            final String texte = brut?.toString() ?? '';
            dernier = texte;
            final bool nationale =
                RegExp(r'Nationale\s*[12]', caseSensitive: false).hasMatch(texte);
            final bool arriveeAffichee =
                !_motifArrivee.hasMatch(texte) || _motifNumeros.hasMatch(texte);
            final bool pret = nationale &&
                (texte.toLowerCase().contains('partants') ||
                    _motifArrivee.hasMatch(texte)) &&
                arriveeAffichee;
            if (pret) {
              t.cancel();
              if (!resultat.isCompleted) resultat.complete(texte);
              return;
            }
          } catch (_) {
            // on réessaie à la prochaine seconde
          }
          if (essais >= 240) {
            t.cancel();
            if (!resultat.isCompleted) {
              if (RegExp(r'Nationale\s*[12]', caseSensitive: false)
                  .hasMatch(dernier)) {
                resultat.complete(dernier);
              } else {
                resultat.completeError('Courses non affichées après 4 minutes');
              }
            }
          }
        });
      },
    );

    try {
      await navigateur.run();
      final String texte =
          await resultat.future.timeout(const Duration(seconds: 260));
      return _analyser(texte);
    } finally {
      minuteur?.cancel();
      await navigateur.dispose();
    }
  }

  InfosJour _analyser(String texte) {
    final List<RegExpMatch> titres =
        RegExp(r'Nationale\s*(\d)', caseSensitive: false)
            .allMatches(texte)
            .toList();
    final int? finListe =
        RegExp(r'Toutes\s+les\s+courses', caseSensitive: false)
            .firstMatch(texte)
            ?.start;

    final List<InfoCourse> trouvees = [];

    for (int i = 0; i < titres.length; i++) {
      final String? numero = titres[i].group(1);
      if (numero != '1' && numero != '2') continue;

      int fin = (i + 1 < titres.length) ? titres[i + 1].start : texte.length;
      if (finListe != null && finListe > titres[i].end && finListe < fin) {
        fin = finListe;
      }

      final InfoCourse? course =
          _lireBloc(texte.substring(titres[i].end, fin));
      if (course != null) trouvees.add(course);
    }

    trouvees.sort((a, b) => _minutes(a.heure).compareTo(_minutes(b.heure)));

    return InfosJour(
      course1: trouvees.isNotEmpty ? trouvees[0] : null,
      course2: trouvees.length > 1 ? trouvees[1] : null,
    );
  }

  int _minutes(String heure) {
    final RegExpMatch? m = RegExp(r'(\d{1,2})h(\d{2})').firstMatch(heure);
    if (m == null) return 9999;
    return int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
  }

  InfoCourse? _lireBloc(String texteBrut) {
    final String bloc = texteBrut.replaceAll(RegExp(r'-\s*\n\s*(?=\d)'), '-');

    final RegExpMatch? heure =
        RegExp(r'(\d{1,2})\s*h\s*(\d{2})').firstMatch(bloc);
    if (heure == null) return null;

    final RegExpMatch? detail = RegExp(
      r'([^\s\-–]+)\s*[-–]\s*(\d+)\s*m\s*[-–]\s*(\d+)\s*Partants',
      caseSensitive: false,
    ).firstMatch(bloc);

    final bool finie = _motifArrivee.hasMatch(bloc);

    if (detail == null && !finie) return null;

    List<int> arrivee = [];
    if (finie) {
      final RegExpMatch? a =
          RegExp(r'(\d{1,2}(?:\s*-\s*\d{1,2}){2,})').firstMatch(bloc);
      if (a != null) {
        arrivee = RegExp(r'\d{1,2}')
            .allMatches(a.group(1)!)
            .map((m) => int.parse(m.group(0)!))
            .toList();
      }
    }

    final Set<int> exclus = {};
    for (final RegExp motif in [
      RegExp(r'(\d{1,2})\s*(?:-|:|\.)?\s*non\s*partant', caseSensitive: false),
      RegExp(r'non\s*partant\s*(?:-|:|n°|n)?\s*(\d{1,2})',
          caseSensitive: false),
      RegExp(r'(\d{1,2})[^\n\d]{0,30}disqualif', caseSensitive: false),
    ]) {
      for (final RegExpMatch m in motif.allMatches(bloc)) {
        final int? k = int.tryParse(m.group(1)!);
        if (k != null && k >= 1 && k <= 30) exclus.add(k);
      }
    }

    final RegExpMatch? ref =
        RegExp(r'\bR\s*(\d+)\s*C\s*(\d+)\b').firstMatch(bloc);
    final String reference =
        ref == null ? '' : 'R${ref.group(1)}C${ref.group(2)}';

    final List<String> lignes = bloc
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .where((l) => !RegExp(r'^R\s*\d+(\s*C\s*\d+)?$').hasMatch(l))
        .where((l) => !RegExp(r'^C\s*\d+$').hasMatch(l))
        .where((l) => !RegExp(r'^\d{1,2}\s*h\s*\d{2}$').hasMatch(l))
        .where((l) => !RegExp(r'^\d{1,2}(\s*-\s*\d{1,2})+$').hasMatch(l))
        .where((l) => !l.toLowerCase().contains('partants'))
        .where((l) => !_motifArrivee.hasMatch(l))
        .where((l) => !_motifExclu.hasMatch(l))
        .where((l) => !RegExp(
              r'^(quint|quart|tierc|multi|2\s*sur\s*4|coupl|pick)',
              caseSensitive: false,
            ).hasMatch(l))
        .toList();

    return InfoCourse(
      reference: reference,
      hippodrome: lignes.isNotEmpty ? lignes[0] : '',
      nom: lignes.length > 1 ? lignes[1] : '',
      heure: '${heure.group(1)}h${heure.group(2)}',
      discipline: detail?.group(1) ?? '',
      distance: detail == null ? '' : '${detail.group(2)} m',
      partants: detail?.group(3) ?? '',
      arrivee: arrivee,
      nonPartants: exclus.toList()..sort(),
    );
  }
}
