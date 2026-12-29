import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';

// Catégories de cotes (mêmes couleurs que la grille de l'accueil)
const Color _couleurFavori = Color(0xFF43A047);
const Color _couleurOutsider = Color(0xFF1E88E5);
const Color _couleurTocard = Color(0xFFE53935);
const Color _couleurSansCote = Color(0xFF757575);

Color _couleurCategorieHisto(double? cote) {
  if (cote == null) return _couleurSansCote;
  if (cote < 10) return _couleurFavori;
  if (cote < 20) return _couleurOutsider;
  return _couleurTocard;
}

const TextStyle _styleLigne =
    TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.normal, height: 1.2);

const TextStyle _styleLabel =
    TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500, height: 1.2);

// Style des numéros dans la vue zoom (gras, comme les numéros de la grille de l'accueil)
const TextStyle _styleValeurZoom = TextStyle(
    color: AppColors.texte, fontSize: 22, fontWeight: FontWeight.bold);

const String _cleHistorique = 'historique_v1';
// Même clé que dans planificateur.dart : jours où l'application a été connectée
const String _cleJoursConnectes = 'jours_connectes_v1';

// Profondeur maximale du calendrier de recherche (même durée que la conservation)
const int _joursCalendrier = 730;

const List<String> _nomsJours = [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];

const List<String> _nomsMois = [
  'janvier',
  'février',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'août',
  'septembre',
  'octobre',
  'novembre',
  'décembre',
];

const List<String> _initialesJours = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];

// Date au format AAAA-MM-JJ, comme celui de l'historique
String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

// Jour en toutes lettres pour le zoom : « jeudi 24/12 »
String _jourLong(String iso) {
  final DateTime? d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${_nomsJours[d.weekday - 1]} '
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

// Date courte pour les cartes : « 24/12 »
String _dateCourte(String jour) {
  final DateTime? d = DateTime.tryParse(jour);
  if (d == null) return jour;
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

String _numeroCourse(String reference) {
  final RegExpMatch? m = RegExp(r'C(\d+)').firstMatch(reference);
  return m == null ? '—' : 'C${m.group(1)}';
}

String _reunion(String reference) {
  final RegExpMatch? m = RegExp(r'R(\d+)').firstMatch(reference);
  return m == null ? '—' : 'R${m.group(1)}';
}

// Valeur texte, ou un tiret si elle n'a pas été enregistrée (anciennes courses)
String _valeurOuTiret(dynamic v) {
  final String t = v?.toString() ?? '';
  return t.isEmpty ? '—' : t;
}

// Nature de la course (Attelé, Plat…) : enregistrée sous « nature » ou « discipline »
String _natureCourse(Map<String, dynamic> c) {
  final String t = (c['nature'] ?? c['discipline'] ?? '').toString();
  return t.isEmpty ? '—' : t;
}

String _partants(dynamic v) {
  final String t = v?.toString() ?? '';
  return t.isEmpty ? '—' : '$t partants';
}

List<dynamic> _groupes(Map<String, dynamic> lignes, String cle) {
  return (lignes[cle] as List<dynamic>?) ?? const [];
}

String _lots(Map<String, dynamic> lignes, String cle) {
  final List<dynamic> groupes = _groupes(lignes, cle);
  final String texte = groupes
      .map((g) => (g as List<dynamic>).join('·'))
      .where((s) => s.isNotEmpty)
      .join('  ');
  return texte.isEmpty ? '—' : texte;
}

// Non-partants entre parenthèses, puis les délaissés, sans libellé
String _lotsToca(Map<String, dynamic> c, Map<String, dynamic> lignes) {
  final List<dynamic> np = (c['nonPartants'] as List<dynamic>?) ?? const [];
  final String delaisses = _lots(lignes, 'TOCA');
  final String npTexte = np.isEmpty ? '' : '(${np.join('·')})';
  if (npTexte.isEmpty) return delaisses;
  if (delaisses == '—') return npTexte;
  return '$npTexte $delaisses';
}

// Trio enregistré avec l'arrivée de la course (vide pour les anciennes courses)
List<dynamic> _trioDe(Map<String, dynamic> c) =>
    (c['trio'] as List<dynamic>?) ?? const [];

// Trio du système 2 (rang), enregistré avec l'arrivée (vide pour les anciennes courses)
List<dynamic> _trioRangDe(Map<String, dynamic> c) =>
    (c['trioRang'] as List<dynamic>?) ?? const [];

// Un groupe du Trio : « Trio » au-dessus de la légende, puis les numéros colorés selon la cote
Widget _groupeTrioHisto(String legende, List<dynamic> nums,
    Map<String, dynamic> cotes, double taille, double tailleLabel) {
  final List<InlineSpan> morceaux = [];
  if (nums.isEmpty) {
    morceaux.add(const TextSpan(text: '—'));
  } else {
    for (int i = 0; i < nums.length; i++) {
      if (i > 0) morceaux.add(const TextSpan(text: '  '));
      final String numero = '${nums[i]}';
      final double? cote = (cotes[numero] as num?)?.toDouble();
      morceaux.add(TextSpan(
        text: numero,
        style: TextStyle(color: _couleurCategorieHisto(cote)),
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
          Text(
            'Trio',
            style: TextStyle(
                color: AppColors.texteSecondaire,
                fontSize: tailleLabel,
                fontWeight: FontWeight.bold),
          ),
          Text(
            legende,
            style: TextStyle(
                color: AppColors.texteSecondaire, fontSize: tailleLabel - 2),
          ),
        ],
      ),
      const SizedBox(width: 6),
      Text.rich(
        TextSpan(
          style: TextStyle(
              color: AppColors.texte,
              fontSize: taille,
              fontWeight: FontWeight.bold),
          children: morceaux,
        ),
        maxLines: 1,
      ),
    ],
  );
}

// Trio complet : système 1 (vote) puis système 2 (rang), séparés par un trait fin
Widget _trioHisto(Map<String, dynamic> c,
    {required double taille, required double tailleLabel}) {
  final Map<String, dynamic> cotes =
      Map<String, dynamic>.from((c['cotes'] as Map?) ?? {});
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _groupeTrioHisto('vote', _trioDe(c), cotes, taille, tailleLabel),
      Container(
        width: 1,
        height: taille + 6,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        color: AppColors.texteSecondaire,
      ),
      _groupeTrioHisto('rang', _trioRangDe(c), cotes, taille, tailleLabel),
    ],
  );
}

// Numéros de l'arrivée de la course, sous forme de texte pour comparaison
Set<String> _arriveeDe(Map<String, dynamic> c) =>
    ((c['arrivee'] as List<dynamic>?) ?? const []).map((e) => '$e').toSet();

// Un numéro du trio (zoom) : coloré selon la cote, entouré d'un cercle s'il est dans l'arrivée
WidgetSpan _numeroTrioZoom(String numero, Map<String, dynamic> cotes,
    Set<String> arrivee, double taille) {
  final double? cote = (cotes[numero] as num?)?.toDouble();
  final Color couleur = _couleurCategorieHisto(cote);
  final Text texte = Text(
    numero,
    style: TextStyle(
        color: couleur,
        fontSize: taille,
        fontWeight: FontWeight.bold,
        height: 1.2),
  );
  if (!arrivee.contains(numero)) {
    return WidgetSpan(alignment: PlaceholderAlignment.middle, child: texte);
  }
  return WidgetSpan(
    alignment: PlaceholderAlignment.middle,
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: couleur, width: 1.5),
      ),
      child: texte,
    ),
  );
}

// Un groupe du Trio (zoom) : « Trio » au-dessus de la légende, puis les numéros entourés si arrivée
Widget _groupeTrioZoom(String legende, List<dynamic> nums,
    Map<String, dynamic> cotes, Set<String> arrivee,
    double taille, double tailleLabel) {
  final List<InlineSpan> morceaux = [];
  if (nums.isEmpty) {
    morceaux.add(const TextSpan(text: '—'));
  } else {
    for (int i = 0; i < nums.length; i++) {
      if (i > 0) morceaux.add(const TextSpan(text: '  '));
      morceaux.add(_numeroTrioZoom('${nums[i]}', cotes, arrivee, taille));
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
          Text(
            'Trio',
            style: TextStyle(
                color: AppColors.texteSecondaire,
                fontSize: tailleLabel,
                fontWeight: FontWeight.bold),
          ),
          Text(
            legende,
            style: TextStyle(
                color: AppColors.texteSecondaire, fontSize: tailleLabel - 2),
          ),
        ],
      ),
      const SizedBox(width: 6),
      Text.rich(
        TextSpan(
          style: TextStyle(
              color: AppColors.texte,
              fontSize: taille,
              fontWeight: FontWeight.bold),
          children: morceaux,
        ),
        maxLines: 1,
      ),
    ],
  );
}

// Trio complet pour le zoom : vote puis rang, séparés par un trait fin, cercles sur l'arrivée
Widget _trioZoom(Map<String, dynamic> c,
    {required double taille, required double tailleLabel}) {
  final Map<String, dynamic> cotes =
      Map<String, dynamic>.from((c['cotes'] as Map?) ?? {});
  final Set<String> arrivee = _arriveeDe(c);
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _groupeTrioZoom('vote', _trioDe(c), cotes, arrivee, taille, tailleLabel),
      Container(
        width: 1,
        height: taille + 6,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        color: AppColors.texteSecondaire,
      ),
      _groupeTrioZoom('rang', _trioRangDe(c), cotes, arrivee, taille, tailleLabel),
    ],
  );
}

// Numéros colorés selon la catégorie de leur cote, pour le zoom
Widget _valeursZoom(
    List<dynamic> groupes, Map<String, dynamic> cotes, String separateur) {
  final List<InlineSpan> morceaux = [];
  for (final dynamic g in groupes) {
    final List<dynamic> nums = g as List<dynamic>;
    if (nums.isEmpty) continue;
    if (morceaux.isNotEmpty) morceaux.add(TextSpan(text: separateur));
    for (int j = 0; j < nums.length; j++) {
      if (j > 0) morceaux.add(const TextSpan(text: '·'));
      final String numero = '${nums[j]}';
      final double? cote = (cotes[numero] as num?)?.toDouble();
      morceaux.add(TextSpan(
        text: numero,
        style: TextStyle(color: _couleurCategorieHisto(cote)),
      ));
    }
  }
  if (morceaux.isEmpty) return const Text('—', style: _styleValeurZoom);
  return Text.rich(TextSpan(style: _styleValeurZoom, children: morceaux));
}

// Une ligne du zoom : libellé et numéros sur la même ligne, pleine largeur
Widget _ligneZoom(String titre, Widget valeurs) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 60,
          child: Text(
            titre,
            style: const TextStyle(
              color: AppColors.texteSecondaire,
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: valeurs,
          ),
        ),
      ],
    ),
  );
}

// H2 : une ligne par groupe (5 en haut, 5 en bas), le libellé n'apparaît qu'une fois
List<Widget> _lignesH2Zoom(
    Map<String, dynamic> lignes, Map<String, dynamic> cotes) {
  final List<dynamic> groupes = _groupes(lignes, 'H2');
  if (groupes.isEmpty) {
    return [_ligneZoom('H2', const Text('—', style: _styleValeurZoom))];
  }
  return [
    for (int i = 0; i < groupes.length; i++)
      _ligneZoom(i == 0 ? 'H2' : '', _valeursZoom([groupes[i]], cotes, '')),
  ];
}

// Jour en toutes lettres avec l'année : « vendredi 25/12/2026 »
String _jourAvecAnnee(String iso) {
  final DateTime? d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${_nomsJours[d.weekday - 1]} '
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

// Bloc d'une course dans le zoom : en-tête, détails, arrivée, puis les couches
Widget _blocCourse(Map<String, dynamic> c) {
  final Map<String, dynamic> lignes =
      Map<String, dynamic>.from((c['lignes'] as Map?) ?? {});
  final Map<String, dynamic> cotes =
      Map<String, dynamic>.from((c['cotes'] as Map?) ?? {});
  final List<dynamic> arr = (c['arrivee'] as List<dynamic>?) ?? const [];
  final String arrivee = arr.isEmpty ? '—' : arr.join('-');
  final String jour = c['jour']?.toString() ?? '';
  final String reference = c['reference']?.toString() ?? '';

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      // Ligne 1 : la date, en grand
      Text(
        _jourAvecAnnee(jour),
        style: const TextStyle(
          color: AppColors.texte,
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
      ),
      const SizedBox(height: 2),
      // Ligne 2 : réunion · course · heure
      Text(
        '${_reunion(reference)} · ${_numeroCourse(reference)} · ${c['heure'] ?? ''}',
        style: const TextStyle(
          color: AppColors.texte,
          fontSize: 15,
          fontWeight: FontWeight.bold,
        ),
      ),
      const SizedBox(height: 3),
      Text(
        '${_valeurOuTiret(c['nom'])} · ${_valeurOuTiret(c['hippodrome'])}',
        style: const TextStyle(color: AppColors.texte, fontSize: 13),
      ),
      Text(
        '${_natureCourse(c)} · ${_valeurOuTiret(c['distance'])} · ${_partants(c['partants'])}',
        style: const TextStyle(color: AppColors.texte, fontSize: 13),
      ),
      const SizedBox(height: 6),
      Text(
        'Arrivée : $arrivee',
        style: const TextStyle(
          color: AppColors.texte,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
      const SizedBox(height: 8),
      _ligneZoom('DM', _valeursZoom(_groupes(lignes, 'DM'), cotes, '  ')),
      _ligneZoom('45 mn', _valeursZoom(_groupes(lignes, '45'), cotes, '  ')),
      _ligneZoom('H1', _valeursZoom(_groupes(lignes, 'H1'), cotes, '  ')),
      ..._lignesH2Zoom(lignes, cotes),
      _ligneZoom('', Text(_lotsToca(c, lignes), style: _styleValeurZoom)),
      // Trio : système 1 (vote) puis système 2 (rang), tout en bas, numéros de l'arrivée entourés
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: _trioZoom(c, taille: 22, tailleLabel: 13),
        ),
      ),
    ],
  );
}

// Vue zoom : toutes les courses, la plus récente en haut, défilement vers les anciennes
class _ZoomHistorique extends StatelessWidget {
  const _ZoomHistorique({required this.courses});

  final List<Map<String, dynamic>> courses;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.fond,
      appBar: AppBar(
        backgroundColor: AppColors.fond,
        foregroundColor: AppColors.texte,
        elevation: 0,
        title: const Text('Détail des courses'),
      ),
      body: SafeArea(
        child: courses.isEmpty
            ? const Center(
                child: Text(
                  'Aucune course enregistrée',
                  style: TextStyle(color: AppColors.texteSecondaire),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: courses.length,
                separatorBuilder: (_, __) => const Divider(
                  height: 24,
                  thickness: 1,
                  color: AppColors.bordure,
                ),
                itemBuilder: (_, i) => _blocCourse(courses[i]),
              ),
      ),
    );
  }
}
class HistoriqueScreen extends StatefulWidget {
  const HistoriqueScreen({super.key});

  @override
  State<HistoriqueScreen> createState() => _HistoriqueScreenState();
}

class _Carte {
  _Carte(this.gauche, this.droite, {this.jour}) : jourVide = null;

  // Jour sans course et sans connexion : une seule ligne, sans colonnes
  _Carte.vide(this.jourVide)
      : gauche = null,
        droite = null,
        jour = jourVide;

  final Map<String, dynamic>? gauche;
  final Map<String, dynamic>? droite;
  final String? jourVide;
  final String? jour;
}

class _HistoriqueScreenState extends State<HistoriqueScreen> {
  List<_Carte> _cartes = [];
  // Toutes les courses, la plus récente en premier (vue zoom)
  List<Map<String, dynamic>> _toutes = [];
  // Jours ayant des courses, et jours de connexion (pour le calendrier)
  Set<String> _joursAvecCourses = {};
  Set<String> _joursConnectes = {};
  bool _charge = false;

  // Calendrier de recherche : replié par défaut, ouvert par la flèche en haut à droite
  bool _calendrierOuvert = false;
  DateTime _moisAffiche = DateTime(DateTime.now().year, DateTime.now().month, 1);
  String _messageCalendrier = '';
  final ScrollController _controleur = ScrollController();
  final Map<String, GlobalKey> _ancres = {};

  @override
  void initState() {
    super.initState();
    _charger();
  }

  @override
  void dispose() {
    _controleur.dispose();
    super.dispose();
  }

  int _minutes(dynamic heure) {
    final RegExpMatch? m =
        RegExp(r'(\d{1,2})h(\d{2})').firstMatch(heure?.toString() ?? '');
    if (m == null) return 0;
    return int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
  }

  Future<void> _charger() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();

    final List<Map<String, dynamic>> liste = [];
    final String? brut = prefs.getString(_cleHistorique);
    if (brut != null) {
      try {
        for (final dynamic e in jsonDecode(brut) as List<dynamic>) {
          liste.add(Map<String, dynamic>.from(e as Map));
        }
      } catch (_) {}
    }

    // Jours où l'application a été connectée (notés à chaque lecture réussie)
    final Set<String> connectes = {};
    final String? brutJours = prefs.getString(_cleJoursConnectes);
    if (brutJours != null) {
      try {
        for (final dynamic j in jsonDecode(brutJours) as List<dynamic>) {
          connectes.add(j.toString());
        }
      } catch (_) {}
    }

    final Map<String, List<Map<String, dynamic>>> parJour = {};
    for (final Map<String, dynamic> e in liste) {
      final String j = e['jour']?.toString() ?? '';
      if (j.isEmpty) continue;
      parJour.putIfAbsent(j, () => []).add(e);
    }
    for (final List<Map<String, dynamic>> du in parJour.values) {
      du.sort((a, b) => _minutes(a['heure']).compareTo(_minutes(b['heure'])));
    }

    final Map<String, List<_Carte>> parDate = {};
    final List<Map<String, dynamic>> toutes = [];
    final List<String> joursAvecCourses = parJour.keys.toList()
      ..sort((a, b) => b.compareTo(a));
    for (final String j in joursAvecCourses) {
      final List<Map<String, dynamic>> du = parJour[j]!;
      parDate[j] = [
        for (int i = 0; i < du.length; i += 2)
          _Carte(du[i], i + 1 < du.length ? du[i + 1] : null, jour: j),
      ];
      toutes.addAll(du.reversed);
    }

    // Jours sans course ni connexion, entre le premier jour connu et hier
    final Set<String> connus = {...parJour.keys, ...connectes};
    DateTime? premier;
    for (final String j in connus) {
      final DateTime? d = DateTime.tryParse(j);
      if (d != null && (premier == null || d.isBefore(premier))) premier = d;
    }
    if (premier != null) {
      final DateTime debut = premier;
      final DateTime maintenant = DateTime.now();
      DateTime jour =
          DateTime(maintenant.year, maintenant.month, maintenant.day - 1);
      while (!jour.isBefore(debut)) {
        final String iso = _iso(jour);
        if (!connus.contains(iso)) parDate[iso] = [_Carte.vide(iso)];
        jour = DateTime(jour.year, jour.month, jour.day - 1);
      }
    }

    final List<String> jours = parDate.keys.toList()
      ..sort((a, b) => b.compareTo(a));
    final List<_Carte> cartes = [for (final String j in jours) ...parDate[j]!];

    if (!mounted) return;
    setState(() {
      _cartes = cartes;
      _toutes = toutes;
      _joursAvecCourses = parJour.keys.toSet();
      _joursConnectes = connectes;
      _charge = true;
    });
  }

  // Un numéro coloré selon sa catégorie, sans trait
  Widget _numeroColore(String numero, Map<String, dynamic> cotes) {
    final double? cote = (cotes[numero] as num?)?.toDouble();
    return Text(numero,
        style: _styleLigne.copyWith(color: _couleurCategorieHisto(cote)));
  }

  // Une ligne : préfixe, puis les numéros séparés par un point blanc
  Widget _rangee(String prefixe, List<dynamic> groupes, Map<String, dynamic> c) {
    final Map<String, dynamic> cotes =
        Map<String, dynamic>.from((c['cotes'] as Map?) ?? {});
    final bool vide = groupes.every((g) => (g as List<dynamic>).isEmpty);
    final List<Widget> morceaux = [Text(prefixe, style: _styleLabel)];
    if (vide) {
      morceaux.add(const Text('—', style: _styleLabel));
    } else {
      bool premier = true;
      for (int i = 0; i < groupes.length; i++) {
        final List<dynamic> nums = groupes[i] as List<dynamic>;
        for (int j = 0; j < nums.length; j++) {
          if (!premier) {
            if (j == 0) morceaux.add(const SizedBox(width: 4));
            morceaux.add(const Text('·', style: _styleLigne));
          }
          premier = false;
          morceaux.add(_numeroColore('${nums[j]}', cotes));
        }
      }
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: morceaux,
      ),
    );
  }

  // H2 : une ligne par groupe (5 en haut, 5 en bas)
  List<Widget> _lignesH2(Map<String, dynamic> c, Map<String, dynamic> lignes) {
    final List<dynamic> groupes = _groupes(lignes, 'H2');
    if (groupes.isEmpty) return [_rangee('H2 ', const [], c)];
    return [
      for (int i = 0; i < groupes.length; i++)
        _rangee(i == 0 ? 'H2 ' : '     ', [groupes[i]], c),
    ];
  }

  Widget _texteAjuste(String texte,
      {required double taille, bool gras = false, Color? couleur}) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        texte,
        maxLines: 1,
        style: TextStyle(
          color: couleur ?? AppColors.texte,
          fontSize: taille,
          fontWeight: gras ? FontWeight.bold : FontWeight.normal,
          height: 1.2,
        ),
      ),
    );
  }

  // Ouvre le zoom avec toutes les courses, la plus récente en haut
  void _ouvrirZoom() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => _ZoomHistorique(courses: _toutes)),
    );
  }

  Widget _cellule(Map<String, dynamic>? c) {
    if (c == null) return const SizedBox.shrink();
    final Map<String, dynamic> lignes =
        Map<String, dynamic>.from((c['lignes'] as Map?) ?? {});
    final String jour = c['jour']?.toString() ?? '';
    final String reference = c['reference']?.toString() ?? '';

    return InkWell(
      onTap: _ouvrirZoom,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _texteAjuste(
              '${_dateCourte(jour)} · ${_numeroCourse(reference)} · ${c['heure'] ?? ''}',
              taille: 11,
              gras: true,
            ),
            _texteAjuste(
                'Arr. ${(c['arrivee'] as List<dynamic>?)?.isEmpty ?? true ? '—' : (c['arrivee'] as List<dynamic>).join('-')}',
                taille: 10,
                gras: true),
            _rangee('DM ', _groupes(lignes, 'DM'), c),
            _rangee('45 ', _groupes(lignes, '45'), c),
            _rangee('H1 ', _groupes(lignes, 'H1'), c),
            ..._lignesH2(c, lignes),
            _texteAjuste(_lotsToca(c, lignes), taille: 10),
            // Trio : système 1 (vote) puis système 2 (rang), tout en bas
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: _trioHisto(c, taille: 11, tailleLabel: 9),
            ),
          ],
        ),
      ),
    );
  }

  // Jour sans connexion : date sur une ligne, message discret en dessous
  Widget _jourSansConnexion(String jour, Key? cle) {
    return Container(
      key: cle,
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.bordure),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _texteAjuste(_jourLong(jour), taille: 11, gras: true),
          _texteAjuste(
            'Application non activée ou non connectée',
            taille: 10,
            couleur: AppColors.texteSecondaire,
          ),
        ],
      ),
    );
  }

  Widget _carte(_Carte c, Key? cle) {
    if (c.jourVide != null) return _jourSansConnexion(c.jourVide!, cle);
    return Container(
      key: cle,
      margin: const EdgeInsets.only(bottom: 5),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.bordure),
        borderRadius: BorderRadius.circular(5),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _cellule(c.gauche)),
            VerticalDivider(width: 1, thickness: 1, color: AppColors.bordure),
            Expanded(child: _cellule(c.droite)),
          ],
        ),
      ),
    );
  }

  // Repère du premier bloc de chaque jour, pour y défiler depuis le calendrier
  GlobalKey _ancre(String jour) => _ancres.putIfAbsent(jour, () => GlobalKey());

  // Défile jusqu'au premier bloc du jour choisi
  void _allerAuJour(String jour) {
    final BuildContext? contexte = _ancres[jour]?.currentContext;
    if (contexte != null) {
      Scrollable.ensureVisible(contexte,
          duration: const Duration(milliseconds: 300));
      return;
    }
    final int index = _cartes.indexWhere((c) => c.jour == jour);
    if (index < 0 || !_controleur.hasClients) return;
    // Hauteur moyenne estimée d'une carte : sert seulement à rapprocher la vue
    final double position = (index * 110.0)
        .clamp(0.0, _controleur.position.maxScrollExtent)
        .toDouble();
    _controleur.jumpTo(position);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? suite = _ancres[jour]?.currentContext;
      if (suite != null) {
        Scrollable.ensureVisible(suite,
            duration: const Duration(milliseconds: 300));
      }
    });
  }

  void _basculerCalendrier() {
    setState(() {
      _calendrierOuvert = !_calendrierOuvert;
      _messageCalendrier = '';
      if (_calendrierOuvert) {
        final DateTime maintenant = DateTime.now();
        _moisAffiche = DateTime(maintenant.year, maintenant.month, 1);
      }
    });
  }

  // Premier mois accessible : deux ans en arrière
  DateTime get _limiteCalendrier {
    final DateTime d =
        DateTime.now().subtract(const Duration(days: _joursCalendrier));
    return DateTime(d.year, d.month, 1);
  }

  void _changerMois(int delta) {
    setState(() {
      _moisAffiche = DateTime(_moisAffiche.year, _moisAffiche.month + delta, 1);
      _messageCalendrier = '';
    });
  }

  // Jour touché : si des courses existent, le calendrier se replie et la liste défile
  void _choisirJour(String jour) {
    if (_joursAvecCourses.contains(jour)) {
      setState(() {
        _calendrierOuvert = false;
        _messageCalendrier = '';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _allerAuJour(jour));
      return;
    }
    setState(() {
      _messageCalendrier = _joursConnectes.contains(jour)
          ? 'Aucune course enregistrée ce jour'
          : 'Application non activée ou non connectée';
    });
  }

  Widget _caseJour(DateTime jour) {
    final String iso = _iso(jour);
    final bool avecCourses = _joursAvecCourses.contains(iso);
    final bool futur = jour.isAfter(DateTime.now());
    final bool tropAncien = jour.isBefore(_limiteCalendrier);
    final bool active = !futur && !tropAncien;
    return InkWell(
      onTap: active ? () => _choisirJour(iso) : null,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '${jour.day}',
            style: TextStyle(
              color: active ? AppColors.texte : AppColors.texteSecondaire,
              fontSize: 13,
              fontWeight: avecCourses ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          Container(
            width: 4,
            height: 4,
            margin: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: avecCourses ? AppColors.texte : Colors.transparent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _panneauCalendrier() {
    final DateTime premier = _moisAffiche;
    final int decalage = premier.weekday - 1;
    final int nombre = DateTime(premier.year, premier.month + 1, 0).day;
    final DateTime maintenant = DateTime.now();
    final bool precedentPossible = _moisAffiche.isAfter(_limiteCalendrier);
    final bool suivantPossible =
        _moisAffiche.isBefore(DateTime(maintenant.year, maintenant.month, 1));

    final List<Widget> cases = [
      for (final String l in _initialesJours)
        Center(
          child: Text(
            l,
            style: const TextStyle(
              color: AppColors.texteSecondaire,
              fontSize: 11,
            ),
          ),
        ),
      for (int i = 0; i < decalage; i++) const SizedBox.shrink(),
      for (int d = 1; d <= nombre; d++)
        _caseJour(DateTime(premier.year, premier.month, d)),
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.bordure),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Mois précédent',
                onPressed: precedentPossible ? () => _changerMois(-1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  '${_nomsMois[premier.month - 1]} ${premier.year}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.texte,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Mois suivant',
                onPressed: suivantPossible ? () => _changerMois(1) : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: cases,
          ),
          if (_messageCalendrier.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _messageCalendrier,
                style: const TextStyle(
                  color: AppColors.texteSecondaire,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _listeCartes() {
    final List<Widget> lignes = [
      if (_calendrierOuvert) _panneauCalendrier(),
    ];
    final Set<String> vus = {};
    for (final _Carte c in _cartes) {
      final String? j = c.jour;
      final Key? cle = (j != null && vus.add(j)) ? _ancre(j) : null;
      lignes.add(_carte(c, cle));
    }
    return lignes;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.fond,
      appBar: AppBar(
        backgroundColor: AppColors.fond,
        foregroundColor: AppColors.texte,
        elevation: 0,
        title: const Text('Historique des courses'),
        actions: [
          IconButton(
            tooltip: _calendrierOuvert
                ? 'Refermer le calendrier'
                : 'Ouvrir le calendrier',
            onPressed: _basculerCalendrier,
            icon: Icon(_calendrierOuvert
                ? Icons.keyboard_arrow_up
                : Icons.keyboard_arrow_down),
          ),
        ],
      ),
      body: SafeArea(
        child: !_charge
            ? const SizedBox.shrink()
            : _cartes.isEmpty
                ? const Center(
                    child: Text(
                      'Aucune course enregistrée',
                      style: TextStyle(color: AppColors.texteSecondaire),
                    ),
                  )
                : ListView(
                    controller: _controleur,
                    padding: const EdgeInsets.all(8),
                    children: _listeCartes(),
                  ),
      ),
    );
  }
}
