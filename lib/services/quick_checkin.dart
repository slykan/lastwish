import 'dart:convert';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:home_widget/home_widget.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Brzo javljanje "I'm OK" bez otvaranja aplikacije:
/// gumb u obavijesti podsjetnika, prečac na ikoni aplikacije i widget na početnom zaslonu.
/// Radi i u pozadinskom isolateu (bez UI-ja), zato samo http + SharedPreferences.
class QuickCheckin {
  static const String _api = 'https://alivecheck.app/api';

  /// Android widget (klasa u android/app/src/main/kotlin/.../CheckinWidgetProvider.kt)
  static const String androidWidget = 'CheckinWidgetProvider';

  /// Javljanje iz aplikacije (npr. prečac ili gumb u obavijesti dok aplikacija radi).
  static final ValueNotifier<int> checkedIn = ValueNotifier<int>(0);

  static Future<void> run({bool fromNotification = false}) async {
    final ok = await post();
    if (ok) checkedIn.value++;
  }

  static Future<Map<String, String>?> _headers() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    if (token == null || token.isEmpty) return null;
    return {
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
  }

  /// Pošalji javljanje serveru. Vraća true ako je uspjelo.
  static Future<bool> post() async {
    try {
      final h = await _headers();
      if (h == null) return false;
      final body = <String, dynamic>{'source': 'quick'};
      try {
        final b = Battery();
        body['battery'] = await b.batteryLevel;
        final st = await b.batteryState;
        body['charging'] = st == BatteryState.charging || st == BatteryState.full;
      } catch (_) {}
      final res = await http
          .post(Uri.parse('$_api/checkin'), headers: h, body: jsonEncode(body))
          .timeout(const Duration(seconds: 15));
      final ok = res.statusCode == 200;
      if (ok) await updateWidget();
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// Osvježi tekst widgeta prema statusu sa servera.
  static Future<void> updateWidget([Map<String, dynamic>? status]) async {
    try {
      status ??= await _fetchStatus();
      if (status == null) return;

      String line;
      final paused = status['paused_until']?.toString();
      if (paused != null && paused.isNotEmpty) {
        final p = DateTime.tryParse(paused)?.toLocal();
        line = p != null ? 'Paused until ${_fmt(p)}' : 'Paused';
      } else {
        final remaining = (status['remaining_seconds'] as num?)?.toInt() ?? 0;
        line = remaining <= 0
            ? 'Check in now!'
            : 'Alert after ${_fmt(DateTime.now().add(Duration(seconds: remaining)))}';
      }

      await HomeWidget.saveWidgetData<String>('lw_line', line);
      await HomeWidget.saveWidgetData<String>('lw_updated', 'Updated ${_fmt(DateTime.now())}');
      await HomeWidget.updateWidget(androidName: androidWidget);
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> _fetchStatus() async {
    try {
      final h = await _headers();
      if (h == null) return null;
      final res = await http.get(Uri.parse('$_api/status'), headers: h).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _fmt(DateTime d) => '${_two(d.day)}.${_two(d.month)}. ${_two(d.hour)}:${_two(d.minute)}';
}

/// Klik na "I'm OK" u Android widgetu (poziva se u pozadini, bez otvaranja aplikacije).
@pragma('vm:entry-point')
Future<void> widgetBackgroundCallback(Uri? uri) async {
  if (uri?.host == 'checkin') {
    await HomeWidget.saveWidgetData<String>('lw_line', 'Checking in…');
    await HomeWidget.updateWidget(androidName: QuickCheckin.androidWidget);
    final ok = await QuickCheckin.post();
    if (!ok) {
      await HomeWidget.saveWidgetData<String>('lw_line', 'Check-in failed – open the app');
      await HomeWidget.updateWidget(androidName: QuickCheckin.androidWidget);
    }
  }
}
