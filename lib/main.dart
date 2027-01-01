import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/accueil_screen.dart';
import 'screens/ecran_code.dart';
import 'services/rappels_lecture.dart';
import 'theme/app_theme.dart';

// Durée passée en arrière-plan au-delà de laquelle le code d'accès est redemandé
const Duration _dureeVerrouillage = Duration(hours: 3);
const String _cleSortie = 'sortie_arriere_plan_v1';

final GlobalKey<NavigatorState> _navigateur = GlobalKey<NavigatorState>();

Future<void> _memoriserSortie() async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  await prefs.setInt(_cleSortie, DateTime.now().millisecondsSinceEpoch);
}

// Vrai si la sortie en arrière-plan date de moins de 3 heures
Future<bool> _sortieRecente() async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final int? t = prefs.getInt(_cleSortie);
  if (t == null) return false;
  final Duration ecart =
      DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(t));
  return !ecart.isNegative && ecart < _dureeVerrouillage;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RappelsLecture.initialiser();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Color(0xFF000000),
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF000000),
    systemNavigationBarDividerColor: Color(0xFF000000),
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
  ));
  final bool codeExiste = await CodeAcces.existeCode();
  final bool accueilDirect = codeExiste && await _sortieRecente();
  if (accueilDirect) CodeAcces.deverrouille = true;
  runApp(PronosticsApp(
    modeDepart: codeExiste ? ModeCode.verrou : ModeCode.creation,
    accueilDirect: accueilDirect,
  ));
}

class PronosticsApp extends StatefulWidget {
  const PronosticsApp({
    super.key,
    required this.modeDepart,
    required this.accueilDirect,
  });

  final ModeCode modeDepart;
  final bool accueilDirect;

  @override
  State<PronosticsApp> createState() => _PronosticsAppState();
}

class _PronosticsAppState extends State<PronosticsApp>
    with WidgetsBindingObserver {
  bool _verrouillageAffiche = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _memoriserSortie();
    } else if (state == AppLifecycleState.resumed) {
      _verifierVerrou();
    }
  }

  // Au retour : code redemandé seulement si l'application est restée 3 heures en arrière-plan
  Future<void> _verifierVerrou() async {
    if (!CodeAcces.deverrouille || _verrouillageAffiche) return;
    if (await _sortieRecente()) return;
    final NavigatorState? nav = _navigateur.currentState;
    if (nav == null) return;
    CodeAcces.deverrouille = false;
    _verrouillageAffiche = true;
    await nav.push(
      MaterialPageRoute(
        builder: (_) =>
            const EcranCode(mode: ModeCode.verrou, retourSimple: true),
      ),
    );
    _verrouillageAffiche = false;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigateur,
      debugShowCheckedModeBanner: false,
      title: 'PMU6-KPAGON',
      theme: AppTheme.sombre,
      home: widget.accueilDirect
          ? const AccueilScreen()
          : EcranCode(mode: widget.modeDepart),
    );
  }
}
