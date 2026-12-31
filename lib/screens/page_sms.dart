import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/config_sms.dart';
import '../theme/app_theme.dart';
import 'ecran_code.dart';

// Page « Code SMS, numéros et accès » : ouverte par le cadenas après le code d'accès
class PageSms extends StatefulWidget {
  const PageSms({super.key});

  @override
  State<PageSms> createState() => _PageSmsState();
}

class _PageSmsState extends State<PageSms> {
  List<String> _numeros = [];
  String? _codeActuel;
  DateTime? _finCode;
  DateTime _debut = DateTime.now();
  String _message = '';
  final TextEditingController _ctrlNumero = TextEditingController();
  final TextEditingController _ctrlCode = TextEditingController();

  @override
  void initState() {
    super.initState();
    _charger();
  }

  @override
  void dispose() {
    _ctrlNumero.dispose();
    _ctrlCode.dispose();
    super.dispose();
  }

  Future<void> _charger() async {
    final List<String> numeros = await ConfigSms.numeros();
    final String? code = await ConfigSms.code();
    final DateTime? fin = await ConfigSms.finCode();
    if (!mounted) return;
    setState(() {
      _numeros = numeros;
      _codeActuel = code;
      _finCode = fin;
    });
  }

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  // ---- Numéros ----

  void _ajouterNumero() {
    final String saisi = _ctrlNumero.text.trim();
    if (saisi.isEmpty) return;
    if (_numeros.contains(saisi)) {
      setState(() => _message = 'Ce numéro est déjà enregistré.');
      return;
    }
    setState(() {
      _numeros = [..._numeros, saisi];
      _message = '';
    });
    _ctrlNumero.clear();
    ConfigSms.enregistrerNumeros(_numeros);
  }

  Future<void> _modifierNumero(int i) async {
    final String? nouveau = await _demanderNumero(_numeros[i]);
    if (nouveau == null || nouveau.trim().isEmpty) return;
    setState(() => _numeros[i] = nouveau.trim());
    ConfigSms.enregistrerNumeros(_numeros);
  }

  void _supprimerNumero(int i) {
    setState(() => _numeros.removeAt(i));
    ConfigSms.enregistrerNumeros(_numeros);
  }

  Future<String?> _demanderNumero(String valeur) {
    final TextEditingController c = TextEditingController(text: valeur);
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.carte,
        content: TextField(
          controller: c,
          keyboardType: TextInputType.phone,
          style: const TextStyle(color: AppColors.texte),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('ANNULER',
                style: TextStyle(color: AppColors.accent)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, c.text),
            child: const Text('OK', style: TextStyle(color: AppColors.accent)),
          ),
        ],
      ),
    );
  }

  // ---- Code SMS ----

  Future<void> _choisirDebut() async {
    final DateTime? choix = await showDatePicker(
      context: context,
      initialDate: _debut,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (choix != null) setState(() => _debut = choix);
  }

  Future<void> _enregistrerCode() async {
    final String code = _ctrlCode.text.trim().toUpperCase();
    // Lettres sans I, L, O ; chiffres sans 0 et 1 ; au moins une lettre et un chiffre
    if (!RegExp(r'^(?=.*[A-HJ-KM-NP-Z])(?=.*[2-9])[A-HJ-KM-NP-Z2-9]{6}$').hasMatch(code)) {
      setState(() => _message =
          'Le code SMS doit contenir exactement 6 caractères : lettres et chiffres, avec au moins une lettre et un chiffre, sans 0, O, 1, I ni L.');
      return;
    }
    await ConfigSms.renouvelerCode(code, _debut);
    final DateTime? fin = await ConfigSms.finCode();
    if (!mounted) return;
    setState(() {
      _codeActuel = code;
      _finCode = fin;
      _message = 'Code SMS enregistré.';
    });
    _ctrlCode.clear();
  }

  // ---- Code d'accès ----

  void _changerCodeAcces() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const EcranCode(mode: ModeCode.changement),
      ),
    );
  }

  // ---- Affichage ----

  Widget _titre(String texte) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(
          texte,
          style: const TextStyle(
            color: AppColors.texte,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      );

  Widget _carte(Widget enfant) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.carte,
          border: Border.all(color: AppColors.bordure),
          borderRadius: BorderRadius.circular(8),
        ),
        child: enfant,
      );

  @override
  Widget build(BuildContext context) {
    // La fin est le jour suivant le dernier jour valable
    final String validite = _finCode == null
        ? 'aucun code'
        : 'valable jusqu\'au ${_date(_finCode!.subtract(const Duration(days: 1)))}';

    return Scaffold(
      backgroundColor: AppColors.fond,
      appBar: AppBar(
        backgroundColor: AppColors.fond,
        iconTheme: const IconThemeData(color: AppColors.texte),
        title: const Text(
          'Code SMS, numéros et accès',
          style: TextStyle(color: AppColors.texte, fontSize: 17),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _titre('1. Code d\'accès de l\'application'),
          _carte(
            Row(
              children: [
                const Expanded(
                  child: Text('Changer le code d\'accès',
                      style: TextStyle(color: AppColors.texte)),
                ),
                OutlinedButton(
                  onPressed: _changerCodeAcces,
                  child: const Text('CHANGER'),
                ),
              ],
            ),
          ),

          _titre('2. Numéros enregistrés'),
          _carte(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_numeros.isEmpty)
                  const Text('Aucun numéro enregistré.',
                      style: TextStyle(color: AppColors.texteSecondaire)),
                for (int i = 0; i < _numeros.length; i++)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _numeros[i],
                          style: const TextStyle(
                            color: AppColors.texte,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.edit, color: AppColors.texte),
                        onPressed: () => _modifierNumero(i),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: AppColors.texte),
                        onPressed: () => _supprimerNumero(i),
                      ),
                    ],
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ctrlNumero,
                        keyboardType: TextInputType.phone,
                        style: const TextStyle(color: AppColors.texte),
                        decoration: const InputDecoration(
                          hintText: 'Nouveau numéro',
                          hintStyle:
                              TextStyle(color: AppColors.texteSecondaire),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add, color: AppColors.accent),
                      onPressed: _ajouterNumero,
                    ),
                  ],
                ),
              ],
            ),
          ),

          _titre('3. Code SMS'),
          _carte(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Code actuel : ${_codeActuel ?? '—'} ($validite)',
                  style: const TextStyle(
                    color: AppColors.texte,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _ctrlCode,
                  keyboardType: TextInputType.text,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 6,
                  style: const TextStyle(color: AppColors.texte),
                  decoration: const InputDecoration(
                    hintText: 'Nouveau code (6 lettres et chiffres, sans 0 O 1 I L)',
                    hintStyle: TextStyle(color: AppColors.texteSecondaire),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Date de début : ${_date(_debut)}',
                        style: const TextStyle(color: AppColors.texte),
                      ),
                    ),
                    OutlinedButton(
                      onPressed: _choisirDebut,
                      child: const Text('DATE'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: _enregistrerCode,
                    child: const Text('ENREGISTRER LE CODE'),
                  ),
                ),
              ],
            ),
          ),

          if (_message.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _message,
                style: const TextStyle(color: AppColors.texteSecondaire),
              ),
            ),
        ],
      ),
    );
  }
}
