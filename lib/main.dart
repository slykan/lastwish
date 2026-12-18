import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:battery_plus/battery_plus.dart';
import 'dart:ui' show DartPluginRegistrant;
import 'screens/splash_screen.dart';
import 'services/quick_checkin.dart';

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

const String _api = 'https://alivecheck.app/api';

/// Postavke lokalnih obavijesti – iste u svakom isolateu (inače bi se izgubio handler za gumb "I'm OK").
const InitializationSettings _initSettings = InitializationSettings(
  android: AndroidInitializationSettings('@mipmap/ic_launcher'),
  iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
);

Future<void> _initNotifications() => flutterLocalNotificationsPlugin.initialize(
      _initSettings,
      onDidReceiveNotificationResponse: _onNotificationResponse,
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );

/// Razina baterije za slanje uz zahtjeve (prazno ako se ne može očitati).
Future<Map<String, dynamic>> _battery() async {
  try {
    final b = Battery();
    final level = await b.batteryLevel;
    final state = await b.batteryState;
    return {'battery': level, 'charging': state == BatteryState.charging || state == BatteryState.full};
  } catch (_) {
    return {};
  }
}

Future<void> _reportBattery() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final b = await _battery();
    if (token == null || b.isEmpty) return;
    await http.post(Uri.parse('$_api/battery'),
        headers: {'Content-Type': 'application/json', 'Accept': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode(b)).timeout(const Duration(seconds: 10));
  } catch (_) {}
}

/// Podsjetnik s gumbom "I'm OK" (Android; server ga šalje kao data poruku tipa "reminder").
Future<void> showReminderNotification(String title, String body) async {
  await flutterLocalNotificationsPlugin.show(
    7,
    title,
    body,
    const NotificationDetails(
      android: AndroidNotificationDetails(
        'reminder_channel',
        'Check-in reminders',
        channelDescription: 'Reminders to check in before the deadline',
        importance: Importance.high,
        priority: Priority.high,
        actions: [
          AndroidNotificationAction('checkin', "I'm OK", showsUserInterface: false, cancelNotification: true),
        ],
      ),
    ),
    payload: 'reminder',
  );
}

/// Klik na obavijest dok aplikacija radi.
void _onNotificationResponse(NotificationResponse r) {
  if (r.actionId == 'checkin') {
    QuickCheckin.run(fromNotification: true);
  }
}

/// Gumb "I'm OK" kad aplikacija nije otvorena: javi se izravno serveru.
@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse r) async {
  if (r.actionId != 'checkin') return;
  DartPluginRegistrant.ensureInitialized();
  final ok = await QuickCheckin.post();
  try {
    await flutterLocalNotificationsPlugin.initialize(_initSettings);
    await flutterLocalNotificationsPlugin.show(
      8,
      ok ? 'Checked in ✓' : 'Check-in failed',
      ok ? 'Your guardians know you are OK.' : 'Open LastWish and tap Check in.',
      const NotificationDetails(android: AndroidNotificationDetails('reminder_channel', 'Check-in reminders')),
    );
  } catch (_) {}
}

Future<void> _sendLocationToServer() async {
  try {
    final permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) return;

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)),
    );

    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    if (token == null) return;

    await http.post(
      Uri.parse('https://alivecheck.app/api/location/update'),
      headers: {'Content-Type': 'application/json', 'Accept': 'application/json', 'Authorization': 'Bearer $token'},
      body: jsonEncode({'latitude': position.latitude, 'longitude': position.longitude, ...await _battery()}),
    ).timeout(const Duration(seconds: 10));
  } catch (e) {
    // silent fail
  }
}

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();

  final type = message.data['type'];

  if (type == 'location_request') {
    await _sendLocationToServer();
    return;
  }

  if (type == 'reminder') {
    await _initNotifications();
    await showReminderNotification(message.data['title'] ?? 'Check-in reminder', message.data['body'] ?? "Tap I'm OK to check in.");
    await _reportBattery();
    return;
  }

  if (type == 'ring' || type == 'alert') {
    final isAlert = type == 'alert';
    final userName = isAlert
        ? (message.data['user_name'] ?? 'Someone')
        : (message.data['guardian_name'] ?? 'Your guardian');
    final title = isAlert
        ? '$userName missed their check-in!'
        : '$userName is calling you!';
    final body = isAlert
        ? '$userName has not checked in on time.'
        : 'Your guardian is sending you an urgent alert.';

    const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'ring_channel',
      'Ring Alerts',
      channelDescription: 'Urgent ring alerts from guardians',
      importance: Importance.max,
      priority: Priority.max,
      fullScreenIntent: true,
      playSound: true,
      enableVibration: true,
      category: AndroidNotificationCategory.alarm,
    );

    const NotificationDetails notificationDetails = NotificationDetails(android: androidDetails);

    await _initNotifications();

    await flutterLocalNotificationsPlugin.show(
      isAlert ? 1 : 0,
      title,
      body,
      notificationDetails,
    );

    FlutterRingtonePlayer().playAlarm(looping: false);

    Timer(const Duration(seconds: 20), () {
      FlutterRingtonePlayer().stop();
    });
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await Firebase.initializeApp();
  } catch (e) {
    debugPrint('Firebase.initializeApp ERROR: $e');
  }


  // Setup local notifications channel
  try {
    await _initNotifications();

    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(const AndroidNotificationChannel(
          'ring_channel',
          'Ring Alerts',
          description: 'Urgent ring alerts from guardians',
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
        ));
  } catch (e) {
    debugPrint('Local notifications init ERROR: $e');
  }

  try {
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    await FirebaseMessaging.instance.requestPermission();
  } catch (e) {
    debugPrint('FirebaseMessaging setup ERROR: $e');
  }

  // Foreground FCM handler
  FirebaseMessaging.onMessage.listen((RemoteMessage message) {
    final type = message.data['type'];
    if (type == 'location_request') {
      _sendLocationToServer();
      return;
    }
    if (type == 'reminder') {
      showReminderNotification(message.data['title'] ?? 'Check-in reminder', message.data['body'] ?? "Tap I'm OK to check in.");
      return;
    }
    if (type == 'ring' || type == 'alert') {
      final isAlert = type == 'alert';
      final userName = isAlert
          ? (message.data['user_name'] ?? 'Someone')
          : (message.data['guardian_name'] ?? 'Your guardian');
      final title = isAlert
          ? '$userName missed their check-in!'
          : '$userName is calling you!';
      final body = isAlert
          ? '$userName has not checked in on time.'
          : 'Your guardian is sending you an urgent alert.';

      flutterLocalNotificationsPlugin.show(
        isAlert ? 1 : 0,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'ring_channel',
            'Ring Alerts',
            importance: Importance.max,
            priority: Priority.max,
            fullScreenIntent: true,
            playSound: true,
            enableVibration: true,
          ),
        ),
      );

      FlutterRingtonePlayer().playAlarm(looping: false);
      Timer(const Duration(seconds: 20), () {
        FlutterRingtonePlayer().stop();
      });
    }
  });

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: SplashScreen(),
    );
  }
}
