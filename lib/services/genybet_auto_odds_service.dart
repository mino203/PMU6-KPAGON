import 'dart:async';
import 'chargeur_page.dart';
import 'lecteur_pronostic.dart';
import 'lecteur_site.dart';

class CoteGenybet {
  final int numero;
  final String nom;
  final double cote;
  final DateTime miseAJour;

  const CoteGenybet({
    required this.numero,
    required this.nom,
    required this.cote,
    required this.miseAJour,
  });
}

class GenybetAutoOddsService {
  /// Trouve chaque jour la page Genybet correspondant à l'InfoCourse (LONACI)
  Future<String?> resoudreUrlCourse(InfoCourse course, DateTime date) async {
    final String jour = '${deux(date.day)}-${deux(date.month)}-${date.year}';
    String? programme;

    for (final String url in [
      'https://genybet.fr',
      'https://genybet.fr',
      'https://genybet.fr',
    ]) {
      try {
        final String html = await telecharger(url);
        if (html.isNotEmpty && !html.contains('Vous êtes perdu')) {
          programme = html;
          break;
        }
      } catch (_) {}
    }

    if (programme == null || programme.isEmpty) return null;

    final String cibleNom = normaliser(course.nom);
    final String cibleHippo = normaliser(course.hippodrome);
    final String cibleRef =
        course.reference.toLowerCase().replaceAll(' ', '');

    final RegExp lien = RegExp(
      r'<a[^>]*href="([^"]*(?:courses/partants-pronostics|course|partants)[^"]*)"[^>]*>(.*?)</a>',
      caseSensitive: false,
      dotAll: true,
    );

    final List<RegExpMatch> liens = lien.allMatches(programme).toList();

    if (cibleNom.isNotEmpty) {
      for (final RegExpMatch m in liens) {
        final String texte = normaliser(sansBalises(m.group(2)!));
        if (texte == cibleNom) {
          return _absolue(m.group(1)!);
        }
      }
      for (final RegExpMatch m in liens) {
        final String texte = normaliser(sansBalises(m.group(2)!));
        if (texte.length >= 4 &&
            (texte.contains(cibleNom) || cibleNom.contains(texte))) {
          return _absolue(m.group(1)!);
        }
      }
    }

    final String slugNom = cibleNom.replaceAll(' ', '-');
    final RegExp rxRef = RegExp(r'^r(\d+)c(\d+)$');
    final RegExpMatch? matchRef = rxRef.firstMatch(cibleRef);

    for (final RegExpMatch m in liens) {
      final String href = (m.group(1) ?? '').toLowerCase();
      if (slugNom.isNotEmpty && href.contains(slugNom)) {
        return _absolue(m.group(1)!);
      }
      if (matchRef != null) {
        final String rNum = matchRef.group(1)!;
        final String cNum = matchRef.group(2)!;
        final bool matchRC = href.contains('r$rNum') && href.contains('c$cNum');
        if (matchRC && (cibleHippo.isEmpty || href.contains(cibleHippo))) {
          return _absolue(m.group(1)!);
        }
      }
    }

    return null;
  }

  /// Récupère une fois toutes les cotes détaillées de la course (en excluant nonPartants)
  Future<List<CoteGenybet>> recupererCotesUneFois(
      InfoCourse course, DateTime date) async {
    final String? urlCourse = await resoudreUrlCourse(course, date);
    if (urlCourse == null) return [];

    final PageLue page = await lirePage(
      urlCourse,
      (html) => _extraireToutesLesCotes(html, course.nonPartants),
    );

    return page.numeros == null ? [] : _dernieresCotes;
  }

  List<CoteGenybet> _dernieresCotes = [];

  List<int>? _extraireToutesLesCotes(String html, List<int> nonPartants) {
    final Map<int, CoteGenybet> map = {};
    final Set<int> exclus = nonPartants.toSet();
    final DateTime maintenant = DateTime.now();

    for (final List<String> c in lignesTableau(html)) {
      if (c.length < 3) continue;
      final int? numero = int.tryParse(c[0].trim());
      if (numero == null || numero < 1 || numero > 30) continue;
      if (exclus.contains(numero)) continue;
      if (normaliser(c.join(' ')).contains('non partant')) continue;

      double? cote;
      for (int i = c.length - 1; i >= 1; i--) {
        final double? val = lireNombre(c[i], exact: true);
        if (val != null && val >= 1.1 && val <= 300.0) {
          cote = val;
          break;
        }
      }
      if (cote == null) continue;

      map[numero] = CoteGenybet(
        numero: numero,
        nom: c.length > 1 ? c[1].trim() : '',
        cote: cote,
        miseAJour: maintenant,
      );
    }

    if (map.length < 6) {
      final RegExp jsonCheval = RegExp(
        r'"(?:numero|numPmu)"\s*:\s*(\d+).*?"(?:nom|name)"\s*:\s*"([^"]+)".*?"(?:cote|rapportProbable|coteProbable)"\s*:\s*"?([0-9]+(?:[.,][0-9]+)?)"?',
        dotAll: true,
      );
      for (final RegExpMatch m in jsonCheval.allMatches(html)) {
        final int? numero = int.tryParse(m.group(1) ?? '');
        final double? cote =
            double.tryParse((m.group(3) ?? '').replaceAll(',', '.'));
        if (numero != null &&
            numero >= 1 &&
            numero <= 30 &&
            !exclus.contains(numero) &&
            cote != null &&
            cote >= 1.1) {
          map[numero] = CoteGenybet(
            numero: numero,
            nom: (m.group(2) ?? '').trim(),
            cote: cote,
            miseAJour: maintenant,
          );
        }
      }
    }

    final List<CoteGenybet> liste = map.values.toList()
      ..sort((a, b) => a.cote.compareTo(b.cote));

    _dernieresCotes = liste;
    if (liste.length < 6) return null;
    return liste.take(6).map((e) => e.numero).toList();
  }

  /// Flux automatique qui rafraîchit les cotes toutes les X secondes pour la course du jour
  Stream<List<CoteGenybet>> surveillerCotes({
    required InfoCourse course,
    Duration intervalle = const Duration(seconds: 45),
  }) async* {
    yield await recupererCotesUneFois(course, DateTime.now());

    await for (final _ in Stream.periodic(intervalle)) {
      yield await recupererCotesUneFois(course, DateTime.now());
    }
  }

  String _absolue(String chemin) {
    return chemin.startsWith('http') ? chemin : 'https://genybet.fr$chemin';
  }
}
