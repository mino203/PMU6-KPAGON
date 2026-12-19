import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

class CourseReference {
  final String reunion;
  final String course;
  final String? titleKeyword;

  CourseReference({
    required this.reunion,
    required this.course,
    this.titleKeyword,
  });

  String get fullCode => '${reunion.toUpperCase()}${course.toUpperCase()}';
}

class RunnerOdds {
  final int number;
  final String name;
  final double? odds;
  final bool isNonRunner;
  final DateTime updatedAt;

  RunnerOdds({
    required this.number,
    required this.name,
    this.odds,
    this.isNonRunner = false,
    required this.updatedAt,
  });

  factory RunnerOdds.fromJson(Map<String, dynamic> json) {
    final raw = json['cote'] ??
        json['rapportProbable'] ??
        json['rapport'] ??
        json['odds'] ??
        json['coteProbable'];

    double? parsed;
    if (raw != null) {
      parsed = double.tryParse(raw.toString().replaceAll(',', '.').trim());
    }

    return RunnerOdds(
      number: int.tryParse(
            (json['numero'] ?? json['numPmu'] ?? json['number'] ?? '0')
                .toString(),
          ) ??
          0,
      name: (json['nom'] ?? json['name'] ?? json['cheval'] ?? '').toString(),
      odds: parsed,
      isNonRunner: json['nonPartant'] == true ||
          json['statut']?.toString().toUpperCase() == 'NON_PARTANT',
      updatedAt: DateTime.now(),
    );
  }
}

class GenybetAutoOddsService {
  final String baseUrl;

  GenybetAutoOddsService({this.baseUrl = 'https://m.genybet.fr'});

  static const Map<String, String> _headers = {
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
    'Accept': 'application/json, text/html, text/plain, */*',
    'Referer': 'https://m.genybet.fr/',
  };

  String _todayIsoDate() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<String?> resolveDailyCourseApiUrl({
    String? customProgramEndpoint,
    required CourseReference reference,
  }) async {
    final programUrl = customProgramEndpoint ?? '$baseUrl/';
    final response = await http.get(
      Uri.parse(programUrl),
      headers: _headers,
    );

    if (response.statusCode != 200) {
      throw Exception('Erreur programme du jour : HTTP ${response.statusCode}');
    }

    final body = response.body.trim();

    if (body.startsWith('{') || body.startsWith('[')) {
      final data = jsonDecode(body);
      final List<dynamic> reunions =
          data is List ? data : (data['reunions'] ?? data['meetings'] ?? []);

      for (final r in reunions) {
        final rCode =
            (r['code'] ?? r['numero'] ?? '').toString().toUpperCase();
        if (rCode == reference.reunion.toUpperCase() ||
            'R$rCode' == reference.reunion.toUpperCase()) {
          final List<dynamic> courses = r['courses'] ?? r['races'] ?? [];
          for (final c in courses) {
            final cCode =
                (c['code'] ?? c['numero'] ?? '').toString().toUpperCase();
            final title =
                (c['libelle'] ?? c['titre'] ?? c['name'] ?? '').toString().toLowerCase();

            final matchesCode = cCode == reference.course.toUpperCase() ||
                'C$cCode' == reference.course.toUpperCase();
            final matchesKeyword = reference.titleKeyword == null ||
                title.contains(reference.titleKeyword!.toLowerCase());

            if (matchesCode && matchesKeyword) {
              final courseId = (c['id'] ?? c['courseId'] ?? '').toString();
              if (courseId.isNotEmpty) {
                return '$baseUrl/api/courses/$courseId/partants';
              }
            }
          }
        }
      }
    }

    final courseLinkRegex = RegExp(
      r'href="([^"]*(?:course|partants|supertop5)[^"]*)"',
      caseSensitive: false,
    );
    for (final match in courseLinkRegex.allMatches(body)) {
      final href = match.group(1) ?? '';
      if (reference.titleKeyword != null &&
          href.toLowerCase().contains(reference.titleKeyword!.toLowerCase())) {
        return href.startsWith('http') ? href : '$baseUrl$href';
      }
    }

    return null;
  }

  Future<List<RunnerOdds>> fetchOddsOnce(String courseOddsUrl) async {
    final response = await http.get(
      Uri.parse(courseOddsUrl),
      headers: _headers,
    );

    if (response.statusCode != 200) {
      throw Exception('Erreur cotes : HTTP ${response.statusCode}');
    }

    final body = response.body.trim();

    if (body.startsWith('{') || body.startsWith('[')) {
      final decoded = jsonDecode(body);
      final List<dynamic> runners = decoded is List
          ? decoded
          : (decoded['partants'] ??
              decoded['runners'] ??
              decoded['chevaux'] ??
              []);

      return runners
          .map((item) => RunnerOdds.fromJson(item as Map<String, dynamic>))
          .toList();
    }

    return _parseOddsFromHtml(body);
  }

  List<RunnerOdds> _parseOddsFromHtml(String html) {
    final List<RunnerOdds> results = [];
    final rowRegex = RegExp(
      r'<tr[^>]*>.*?<td[^>]*>\s*(\d{1,2})\s*</td>.*?<td[^>]*>(.*?)</td>.*?<td[^>]*>\s*(\d+(?:[.,]\d+)?)\s*</td>.*?</tr>',
      dotAll: true,
      caseSensitive: false,
    );

    for (final match in rowRegex.allMatches(html)) {
      final numParsed = int.tryParse(match.group(1) ?? '0') ?? 0;
      final cleanName = (match.group(2) ?? '')
          .replaceAll(RegExp(r'<[^>]*>'), '')
          .trim();
      final oddsParsed = double.tryParse(
        (match.group(3) ?? '').replaceAll(',', '.'),
      );

      if (numParsed > 0 && cleanName.isNotEmpty) {
        results.add(
          RunnerOdds(
            number: numParsed,
            name: cleanName,
            odds: oddsParsed,
            updatedAt: DateTime.now(),
          ),
        );
      }
    }

    return results;
  }

  Stream<List<RunnerOdds>> watchOddsByReference({
    String? customProgramEndpoint,
    String? directCourseOddsUrl,
    required CourseReference reference,
    Duration refreshInterval = const Duration(seconds: 45),
  }) async* {
    final targetUrl = directCourseOddsUrl ??
        await resolveDailyCourseApiUrl(
          customProgramEndpoint: customProgramEndpoint,
          reference: reference,
        );

    if (targetUrl == null) {
      throw Exception(
        'Course introuvable le ${_todayIsoDate()} pour ${reference.fullCode}',
      );
    }

    yield await fetchOddsOnce(targetUrl);

    await for (final _ in Stream.periodic(refreshInterval)) {
      yield await fetchOddsOnce(targetUrl);
    }
  }
}
