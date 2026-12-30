import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';
import 'accueil_screen.dart';

enum ModeCode { creation, verrou, changement }

class CodeAcces {
  CodeAcces._();

  static const String _cle = 'code_acces_v1';
  static const String _cleHeure = 'dernier_deverrouillage_v1';
  static const Duration _duree = Duration(hours: 7);
  static bool deverrouille = false;

  static String _empreinte(String code) =>
      sha256.convert(utf8.encode('pmu6-kpagon|$code')).toString();

  static Future<bool> existeCode() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getString(_cle) != null;
  }

  static Future<void> enregistrer(String code) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cle, _empreinte(code));
  }

  static Future<bool> verifier(String code) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getString(_cle) == _empreinte(code);
  }

  static Future<void> memoriserDeverrouillage() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_cleHeure, DateTime.now().millisecondsSinceEpoch);
  }

  static Future<bool> deverrouilleRecemment() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final int? t = prefs.getInt(_cleHeure);
    if (t == null) return false;
    final Duration ecart =
        DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(t));
    return !ecart.isNegative && ecart < _duree;
  }
}

class EcranCode extends StatefulWidget {
  const EcranCode({super.key, required this.mode, this.retourSimple = false});

  final ModeCode mode;
  // Vrai quand la page est affichée par-dessus l'accueil (retour à l'accueil sans le recharger)
  final bool retourSimple;

  @override
  State<EcranCode> createState() => _EcranCodeState();
}

class _EcranCodeState extends State<EcranCode> {
  static const TextStyle _styleTouche = TextStyle(
    color: AppColors.texte,
    fontSize: 22,
    fontWeight: FontWeight.bold,
  );

  String _saisie = '';
  String _premier = '';
  String _message = '';
  int _phase = 0;
  int _echecs = 0;
  bool _occupe = false;

  String get _titre {
    switch (widget.mode) {
      case ModeCode.creation:
        return _phase == 0
            ? 'Choisissez un code à 6 chiffres'
            : 'Confirmez le code';
      case ModeCode.verrou:
        return 'Entrez votre code';
      case ModeCode.changement:
        if (_phase == 0) return "Entrez l'ancien code";
        if (_phase == 1) return 'Entrez le nouveau code';
        return 'Confirmez le nouveau code';
    }
  }

  void _ajouter(String chiffre) {
    if (_occupe || _saisie.length >= 6) return;
    setState(() => _saisie += chiffre);
    if (_saisie.length == 6) _valider();
  }

  void _effacer() {
    if (_occupe || _saisie.isEmpty) return;
    setState(() => _saisie = _saisie.substring(0, _saisie.length - 1));
  }

  void _echec() {
    _echecs++;
    if (_echecs >= 3) {
      SystemNavigator.pop();
      return;
    }
    setState(() => _message = 'Code incorrect. Essai $_echecs sur 3.');
  }

  Future<void> _ouvrirAccueil() async {
    CodeAcces.deverrouille = true;
    await CodeAcces.memoriserDeverrouillage();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const AccueilScreen()),
    );
  }

  Future<void> _valider() async {
    _occupe = true;
    final String code = _saisie;
    setState(() => _saisie = '');

    switch (widget.mode) {
      case ModeCode.creation:
        if (_phase == 0) {
          _premier = code;
          setState(() {
            _phase = 1;
            _message = '';
          });
        } else if (code == _premier) {
          await CodeAcces.enregistrer(code);
          if (!mounted) return;
          await _ouvrirAccueil();
        } else {
          setState(() {
            _phase = 0;
            _premier = '';
            _message = 'Les codes ne correspondent pas. Recommencez.';
          });
        }
        break;

      case ModeCode.verrou:
        if (await CodeAcces.verifier(code)) {
          if (!mounted) return;
          if (widget.retourSimple) {
            CodeAcces.deverrouille = true;
            Navigator.of(context).pop();
          } else {
            await _ouvrirAccueil();
          }
        } else {
          _echec();
        }
        break;

      case ModeCode.changement:
        if (_phase == 0) {
          if (await CodeAcces.verifier(code)) {
            if (!mounted) return;
            setState(() {
              _phase = 1;
              _message = '';
            });
          } else {
            _echec();
          }
        } else if (_phase == 1) {
          _premier = code;
          setState(() {
            _phase = 2;
            _message = '';
          });
        } else if (code == _premier) {
          await CodeAcces.enregistrer(code);
          if (!mounted) return;
          Navigator.of(context).pop(true);
        } else {
          setState(() {
            _phase = 1;
            _premier = '';
            _message = 'Les codes ne correspondent pas. Recommencez.';
          });
        }
        break;
    }
    _occupe = false;
  }

  Widget _touche(Widget enfant, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.all(6),
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(64),
          side: const BorderSide(color: AppColors.bordure),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: enfant,
      ),
    );
  }

  Widget _clavier() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final String ligne in ['123', '456', '789'])
          Row(
            children: [
              for (final String c in ligne.split(''))
                Expanded(
                  child: _touche(Text(c, style: _styleTouche), () => _ajouter(c)),
                ),
            ],
          ),
        Row(
          children: [
            const Expanded(child: SizedBox(height: 72)),
            Expanded(
              child: _touche(Text('0', style: _styleTouche), () => _ajouter('0')),
            ),
            Expanded(
              child: _touche(
                const Icon(Icons.backspace_outlined, color: AppColors.texte),
                _effacer,
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: widget.mode == ModeCode.changement,
      child: Scaffold(
        backgroundColor: AppColors.fond,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Spacer(),
                Text(
                  _titre,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.texte,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (int i = 0; i < 6; i++)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _saisie.length
                              ? AppColors.accent
                              : Colors.transparent,
                          border: Border.all(
                              color: AppColors.texte, width: 1.5),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 40,
                  child: Text(
                    _message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.texteSecondaire,
                      fontSize: 13,
                    ),
                  ),
                ),
                const Spacer(),
                _clavier(),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
