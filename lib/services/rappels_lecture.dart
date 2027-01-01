import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'calendrier_lectures.dart';
import 'lecteur_site.dart';

// Rappels avant les lectures H2 et H1, pour les deux courses du jour.
// Une notification avec son et vibration est programmée ; l'application n'a pas besoin d'être ouverte.
class RappelsLecture {
  RappelsLecture._();

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static const String _idCanal = 'rappels_lecture';
  static const String _nomCanal = 'Rappels des lectures';

  // Minutes avant le départ : H2 moins 10 (120 + 10) puis H1 moins 10 (60 + 10)
  static const List<int> _minutesAvantDepart = [130, 70];

  static const AndroidNotificationDetails _details = AndroidNotificationDetails(
    _idCanal,
    _nomCanal,
    channelDescription: 'Rappel avant les lectures H2 et H1',
    importance: Importance.high,
    priority: Priority.high,
    playSound: true,
    enableVibration: true,
  );

  // Crée le canal (son et vibration activés par défaut ; le réglage se change dans les paramètres du téléphone)
  static Future<void> initialiser() async {
    tzdata.initializeTimeZones();
    const InitializationSettings reglages = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _plugin.initialize(reglages);
    final AndroidFlutterLocalNotificationsPlugin? android =
        _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(const AndroidNotificationChannel(
      _idCanal,
      _nomCanal,
      description: 'Rappel avant les lectures H2 et H1',
      importance: Importance.high,
      playSound: true,
      enableVibration: true,
    ));
    await android?.requestNotificationsPermission();
    await android?.requestExactAlarmsPermission();
  }

  // Remplace tous les rappels par ceux des courses du jour
  static Future<void> programmer(InfosJour infos) async {
    await _plugin.cancelAll();
    final DateTime maintenant = DateTime.now();
    final List<InfoCourse?> courses = [infos.course1, infos.course2];
    for (int c = 0; c < courses.length; c++) {
      final InfoCourse? course = courses[c];
      if (course == null) continue;
      final DateTime? depart = CalendrierLectures.depart(course, maintenant);
      if (depart == null) continue;
      for (int k = 0; k < _minutesAvantDepart.length; k++) {
        final DateTime moment =
            depart.subtract(Duration(minutes: _minutesAvantDepart[k]));
        if (!moment.isAfter(maintenant)) continue;
        final String lecture = k == 0 ? 'H2' : 'H1';
        await _plugin.zonedSchedule(
          c * 2 + k + 1,
          'PMU6-KPAGON',
          'Lecture $lecture dans 10 minutes : ouvrez l\'application',
          tz.TZDateTime.from(moment, tz.UTC),
          const NotificationDetails(android: _details),
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        );
      }
    }
  }
}
