import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Detekcija pada: na Androidu nativni foreground servis (FallDetectionService.kt).
/// Uključenost se pamti u SharedPreferences ('fall_detection'), servis je čita i nakon paljenja mobitela.
class FallDetection {
  static const _ch = MethodChannel('lastwish/fall');
  static const _key = 'fall_detection';

  static bool get supported => Platform.isAndroid;

  static Future<bool> isEnabled() async {
    if (!supported) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_key) ?? false;
  }

  static Future<bool> setEnabled(bool on) async {
    if (!supported) return false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, on);
    try {
      await _ch.invokeMethod(on ? 'start' : 'stop');
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Ako je uključena, a servis ne radi (npr. aplikacija ubijena), pokreni ga ponovno.
  static Future<void> ensureRunning() async {
    if (!await isEnabled()) return;
    try {
      final running = await _ch.invokeMethod<bool>('running') ?? false;
      if (!running) await _ch.invokeMethod('start');
    } catch (_) {}
  }

  static Future<void> test() async {
    try { await _ch.invokeMethod('test'); } catch (_) {}
  }

  static Future<void> imOk() async {
    try { await _ch.invokeMethod('ok'); } catch (_) {}
  }

  /// Sekunde do slanja uzbune, -1 ako nema odbrojavanja.
  static Future<int> secondsLeft() async {
    if (!supported) return -1;
    try {
      return await _ch.invokeMethod<int>('secondsLeft') ?? -1;
    } catch (_) {
      return -1;
    }
  }

  static bool _dialogOpen = false;

  /// Ako upravo teče odbrojavanje nakon pada, prikaži veliki gumb "I'M OK" preko aplikacije.
  static Future<void> showCountdownIfActive(BuildContext context) async {
    if (_dialogOpen || await secondsLeft() < 0 || !context.mounted) return;
    _dialogOpen = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _CountdownDialog(),
    );
    _dialogOpen = false;
  }
}

class _CountdownDialog extends StatefulWidget {
  const _CountdownDialog();

  @override
  State<_CountdownDialog> createState() => _CountdownDialogState();
}

class _CountdownDialogState extends State<_CountdownDialog> {
  int _left = 30;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _poll();
    _t = Timer.periodic(const Duration(milliseconds: 500), (_) => _poll());
  }

  Future<void> _poll() async {
    final s = await FallDetection.secondsLeft();
    if (!mounted) return;
    if (s < 0) {
      _t?.cancel();
      Navigator.of(context).pop();
      return;
    }
    setState(() => _left = s);
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF1A1035),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.personal_injury, color: Color(0xFFFF5E5E), size: 48),
            const SizedBox(height: 12),
            const Text('Did you fall?', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text('Your guardians will be alerted in $_left s',
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 15)),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 64,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: () async {
                  await FallDetection.imOk();
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: const Text("I'M OK", style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
