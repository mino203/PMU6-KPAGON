import 'dart:async';
import 'dart:convert';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import '../models/site.dart';
import 'lecteur_pronostic.dart';

class PageLue {
  final bool repondu;
  final List<int> numeros;
  const PageLue(this.repondu, this.numeros);
}

String adresseComplete(String adresse) {
  final String a = adresse.trim();
  if (a.isEmpty) return '';
  return a.startsWith('http://') || a.startsWith('https://')
      ? a
      : 'https://$a';
}

/// Charge le HTML d'une page (cache-friendly côté appelant) en privilégiant
/// la requête HTTP rapide, puis le navigateur invisible en file (1 à la fois),
/// puis le repli bureau.
Future<String?> chargerHtmlPage(
  String adresse, {
  bool forcerNavigateur = false,
}) async {
  final String url = adresseComplete(adresse);
  if (url.isEmpty) return null;

  if (forcerNavigateur) {
    return _navigateurEnFile(url);
  }

  final List<Future<String?> Function(String)> protocoles = [
    _simple,
    _navigateurEnFile,
    _ordinateur,
  ];

  for (final Future<String?> Function(String) protocole in protocoles) {
    try {
      final String? html = await protocole(url);
      if (html != null && html.trim().isNotEmpty) {
        return html;
      }
    } catch (_) {
      // Passe au protocole suivant.
    }
  }
  return null;
}

// Essaie 3 façons d'obtenir la page, dans l'ordre :
// 1. téléchargement simple ; 2. navigateur invisible ; 3. version ordinateur.
// S'arrête dès que 5 numéros sont trouvés.
Future<PageLue> lirePage(
  String adresse,
  List<int>? Function(String html) extraire,
) async {
  final String url = adresseComplete(adresse);
  if (url.isEmpty) return const PageLue(false, []);

  final List<Future<String?> Function(String)> protocoles = [
    _simple,
    _navigateurEnFile,
    _ordinateur,
  ];

  bool repondu = false;
  for (final Future<String?> Function(String) protocole in protocoles) {
    String? html;
    try {
      html = await protocole(url);
    } catch (_) {
      html = null;
    }
    if (html == null || html.trim().isEmpty) continue;
    repondu = true;
    final List<int>? numeros = extraire(html);
    if (numeros != null && numeros.length >= 5) {
      return PageLue(true, numeros);
    }
  }
  return PageLue(repondu, const []);
}

ResultatCourse resultatDePage(PageLue p) {
  if (p.numeros.length >= 5) {
    return ResultatCourse.numeros(EtatSite.accessibleAvecPronostic, p.numeros);
  }
  return ResultatCourse(
    p.repondu ? EtatSite.accessibleSansPronostic : EtatSite.inaccessible,
  );
}

const Map<String, String> _entetesMobile = {
  'User-Agent':
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36',
  'Accept-Language': 'fr-FR,fr;q=0.9',
};

const Map<String, String> _entetesOrdinateur = {
  'User-Agent':
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120.0 Safari/537.36',
  'Accept-Language': 'fr-FR,fr;q=0.9',
};

Future<String?> _simple(String url) async {
  final http.Response reponse = await http
      .get(Uri.parse(url), headers: _entetesMobile)
      .timeout(const Duration(seconds: 6));
  if (reponse.statusCode != 200) return null;
  return utf8.decode(reponse.bodyBytes, allowMalformed: true);
}

// Un seul navigateur invisible à la fois : les lectures en parallèle attendent leur tour
Future<void> _fileNavigateur = Future<void>.value();

Future<String?> _navigateurEnFile(String url) {
  final Completer<String?> fin = Completer<String?>();
  _fileNavigateur = _fileNavigateur.then((_) async {
    try {
      fin.complete(await _navigateur(url));
    } catch (_) {
      fin.complete(null);
    }
  });
  return fin.future;
}

String? _decoderHtmlJs(dynamic brut) {
  if (brut == null) return null;
  final String texte = brut.toString();
  if (texte.isEmpty || texte == 'null') return null;
  if (texte.startsWith('"') && texte.endsWith('"')) {
    try {
      final dynamic decode = jsonDecode(texte);
      if (decode is String) return decode;
    } catch (_) {
      // Garde le texte brut si non décodable.
    }
  }
  return texte;
}

Future<String?> _navigateur(String url) async {
  final Completer<String?> resultat = Completer<String?>();
  Timer? minuteur;

  final HeadlessInAppWebView navigateur = HeadlessInAppWebView(
    initialUrlRequest: URLRequest(url: WebUri(url)),
    initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
    onLoadStop: (controleur, _) {
      minuteur?.cancel();
      minuteur = Timer(const Duration(seconds: 3), () async {
        try {
          final dynamic brut = await controleur.evaluateJavascript(
            source: 'document.documentElement.outerHTML',
          );
          final String? html = _decoderHtmlJs(brut);
          if (!resultat.isCompleted) resultat.complete(html);
        } catch (_) {
          if (!resultat.isCompleted) resultat.complete(null);
        }
      });
    },
  );

  try {
    await navigateur.run();
    return await resultat.future
        .timeout(const Duration(seconds: 8), onTimeout: () => null);
  } catch (_) {
    return null;
  } finally {
    minuteur?.cancel();
    await navigateur.dispose();
  }
}

Future<String?> _ordinateur(String url) async {
  final http.Response reponse = await http
      .get(Uri.parse(url), headers: _entetesOrdinateur)
      .timeout(const Duration(seconds: 5));
  if (reponse.statusCode != 200) return null;
  return utf8.decode(reponse.bodyBytes, allowMalformed: true);
}
