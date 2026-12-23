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
    TextStyle(color: AppColors.texte, fontSize: 10, height: 1.2);

// Style des numéros dans la vue zoom
const TextStyle _styleValeurZoom = TextStyle(
    color: AppColors.texte, fontSize: 22, fontWeight: FontWeight.bold);

class HistoriqueScreen extends StatefulWidget {
  const HistoriqueScreen({super.key});

  @override
  State<HistoriqueScreen> createState() => _HistoriqueScreenState();
}

class _Carte {
  _Carte(this.gauche, this.droite);

  final Map<String, dynamic>? gauche;
  final Map<String, dynamic>? droite;
}

class _HistoriqueScreenState extends State<HistoriqueScreen> {
  List<_Carte> _cartes = [];
  bool _charge = false;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  int _minutes(dynamic heure) {
    final RegExpMatch? m =
        RegExp(r'(\d{1,2})h(\d{2})').firstMatch(heure?.toString() ?? '');
    if (m == null) return 0;
    return int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
  }

  Future<void> _charger() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? brut = prefs.getString('historique_v1');
    final List<Map<String, dynamic>> liste = [];
    if (brut != null) {
      try {
        for (final dynamic e in jsonDecode(brut) as List<dynamic>) {
          liste.add(Map<String, dynamic>.from(e as Map));
        }
      } catch (_) {}
    }

    final Map<String, List<Map<String, dynamic>>> parJour = {};
    for (final Map<String, dynamic> e in liste) {
      parJour.putIfAbsent(e['jour']?.toString() ?? '', () => []).add(e);
    }

    final List<String> jours = parJour.keys.toList()
      ..sort((a, b) => b.compareTo(a));

    final List<_Carte> cartes = [];
    for (final String j in jours) {
      final List<Map<String, dynamic>> du = parJour[j]!
        ..sort((a, b) => _minutes(a['heure']).compareTo(_minutes(b['heure'])));
      for (int i = 0; i < du.length; i += 2) {
        cartes.add(_Carte(du[i], i + 1 < du.length ? du[i + 1] : null));
      }
    }

    if (!mounted) return;
    setState(() {
      _cartes = cartes;
      _charge = true;
    });
  }

  String _lots(Map<String, dynamic> lignes, String cle) {
    final List<dynamic> groupes = (lignes[cle] as List<dynamic>?) ?? const [];
    final String texte = groupes
        .map((g) => (g as List<dynamic>).join('·'))
        .where((s) => s.isNotEmpty)
        .join('  ');
    return texte.isEmpty ? '—' : texte;
  }

  // H2 : une ligne par groupe (5 en haut, 5 en bas), sans séparateur '|'
  String _lotsEnLignes(Map<String, dynamic> lignes, String cle) {
    final List<dynamic> groupes = (lignes[cle] as List<dynamic>?) ?? const [];
    final String texte = groupes
        .map((g) => (g as List<dynamic>).join('·'))
        .where((s) => s.isNotEmpty)
        .join('\n');
    return texte.isEmpty ? '—' : texte;
  }

  List<dynamic> _groupes(Map<String, dynamic> lignes, String cle) {
    return (lignes[cle] as List<dynamic>?) ?? const [];
  }

  // Un numéro coloré selon sa catégorie, suivi d'un petit trait de la même couleur
  Widget _numeroColore(String numero, Map<String, dynamic> cotes) {
    final double? cote = (cotes[numero] as num?)?.toDouble();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(numero,
            style: _styleLigne.copyWith(
                color: _couleurCategorieHisto(cote))),
        Container(width: 12, height: 2, color: _couleurCategorieHisto(cote)),
      ],
    );
  }

  // Une ligne : préfixe, puis les numéros de chaque groupe avec leur couleur
  Widget _rangee(String prefixe, List<dynamic> groupes, Map<String, dynamic> c) {
    final Map<String, dynamic> cotes =
        Map<String, dynamic>.from((c['cotes'] as Map?) ?? {});
    final bool vide = groupes.every((g) => (g as List<dynamic>).isEmpty);
    final List<Widget> morceaux = [Text(prefixe, style: _styleLigne)];
    if (vide) {
      morceaux.add(const Text('—', style: _styleLigne));
    } else {
      for (int i = 0; i < groupes.length; i++) {
        if (i > 0) morceaux.add(const SizedBox(width: 6));
        final List<dynamic> nums = groupes[i] as List<dynamic>;
        for (int j = 0; j < nums.length; j++) {
          if (j > 0) morceaux.add(const Text('·', style: _styleLigne));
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

  // Non-partants entre parenthèses, puis les délaissés, sans libellé
  String _lotsToca(Map<String, dynamic> c, Map<String, dynamic> lignes) {
    final List<dynamic> np = (c['nonPartants'] as List<dynamic>?) ?? const [];
    final String delaisses = _lots(lignes, 'TOCA');
    final String npTexte = np.isEmpty ? '' : '(${np.join('·')})';
    if (npTexte.isEmpty) return delaisses;
    if (delaisses == '—') return npTexte;
    return '$npTexte $delaisses';
  }

  // Numéros de la vue zoom, colorés selon la catégorie de leur cote
  Widget _valeursZoom(Map<String, dynamic> lignes, String cle,
      Map<String, dynamic> cotes, String separateurGroupes) {
    final List<InlineSpan> morceaux = [];
    for (final dynamic g in _groupes(lignes, cle)) {
      final List<dynamic> nums = g as List<dynamic>;
      if (nums.isEmpty) continue;
      if (morceaux.isNotEmpty) morceaux.add(TextSpan(text: separateurGroupes));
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

  String _dateCourte(String jour) {
    final DateTime? d = DateTime.tryParse(jour);
    if (d == null) return jour;
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
  }

  String _numeroCourse(String reference) {
    final RegExpMatch? m = RegExp(r'C(\d+)').firstMatch(reference);
    return m == null ? '—' : 'C${m.group(1)}';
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

  void _ouvrirZoom(Map<String, dynamic> c) {
    final Map<String, dynamic> lignes =
        Map<String, dynamic>.from((c['lignes'] as Map?) ?? {});
    final Map<String, dynamic> cotes =
        Map<String, dynamic>.from((c['cotes'] as Map?) ?? {});
    final List<dynamic> arr = (c['arrivee'] as List<dynamic>?) ?? const [];
    final String arrivee = arr.isEmpty ? '—' : arr.join('-');
    final String reference = c['reference']?.toString() ?? '';

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: AppColors.fond,
          appBar: AppBar(
            backgroundColor: AppColors.fond,
            foregroundColor: AppColors.texte,
            elevation: 0,
            title: Text(
                '${_dateCourte(c['jour']?.toString() ?? '')} · ${_numeroCourse(reference)} · ${c['heure'] ?? ''}'),
          ),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: ListView(
              children: [
                Text('Arrivée : $arrivee',
                    style: const TextStyle(
                        color: AppColors.texte,
                        fontSize: 20,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 16),
                _ligneZoom('DM', _valeursZoom(lignes, 'DM', cotes, '  ')),
                _ligneZoom('45 mn', _valeursZoom(lignes, '45', cotes, '  ')),
                _ligneZoom('H1', _valeursZoom(lignes, 'H1', cotes, '  ')),
                _ligneZoom('H2', _valeursZoom(lignes, 'H2', cotes, '\n')),
                _ligneZoom(
                    '',
                    Text(_lotsToca(c, lignes),
                        style: _styleValeurZoom)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _ligneZoom(String titre, Widget valeurs) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titre,
              style: const TextStyle(
                  color: AppColors.texteSecondaire,
                  fontSize: 13,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          valeurs,
        ],
      ),
    );
  }

  Widget _cellule(Map<String, dynamic>? c) {
    if (c == null) return const SizedBox.shrink();
    final List<dynamic> arr = (c['arrivee'] as List<dynamic>?) ?? const [];
    final Map<String, dynamic> lignes =
        Map<String, dynamic>.from((c['lignes'] as Map?) ?? {});
    final String arrivee = arr.isEmpty ? '—' : arr.join('-');
    final String jour = c['jour']?.toString() ?? '';
    final String reference = c['reference']?.toString() ?? '';

    return InkWell(
      onTap: () => _ouvrirZoom(c),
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
            _texteAjuste('Arr. $arrivee', taille: 10, gras: true),
            _rangee('DM ', _groupes(lignes, 'DM'), c),
            _rangee('45 ', _groupes(lignes, '45'), c),
            _rangee('H1 ', _groupes(lignes, 'H1'), c),
            ..._lignesH2(c, lignes),
            _texteAjuste(_lotsToca(c, lignes), taille: 10),
          ],
        ),
      ),
    );
  }

  Widget _carte(_Carte c) {
    return Container(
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.fond,
      appBar: AppBar(
        backgroundColor: AppColors.fond,
        foregroundColor: AppColors.texte,
        elevation: 0,
        title: const Text('Historique des courses'),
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
                    padding: const EdgeInsets.all(8),
                    children: [for (final c in _cartes) _carte(c)],
                  ),
      ),
    );
  }
}
