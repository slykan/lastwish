import 'package:flutter/material.dart';

import '../../../services/api_service.dart';

String _two(int n) => n.toString().padLeft(2, '0');
String formatLocal(DateTime d) => '${_two(d.day)}.${_two(d.month)}.${d.year} ${_two(d.hour)}:${_two(d.minute)}';

/// Gumbi ispod kruga: "Pause" i "SOS".
class SafetyActions extends StatelessWidget {
  final bool paused;
  final VoidCallback onChanged;

  const SafetyActions({super.key, required this.paused, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        children: [
          if (!paused)
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white70,
                  side: BorderSide(color: Colors.white.withOpacity(0.25)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.pause_circle_outline, size: 20),
                label: const Text('Pause'),
                onPressed: () => _pause(context),
              ),
            ),
          if (!paused) const SizedBox(width: 12),
          Expanded(
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.sos, size: 22),
              label: const Text('SOS', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.2)),
              onPressed: () => _sos(context),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pause(BuildContext context) async {
    final now = DateTime.now();
    final izbor = await showModalBottomSheet<DateTime>(
      context: context,
      backgroundColor: const Color(0xFF1A1035),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        Widget opt(String t, DateTime d) => ListTile(
              leading: const Icon(Icons.schedule, color: Color(0xFF9B7FE4)),
              title: Text(t, style: const TextStyle(color: Colors.white)),
              subtitle: Text('until ${formatLocal(d)}', style: TextStyle(color: Colors.white.withOpacity(0.5))),
              onTap: () => Navigator.pop(ctx, d),
            );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 20, 20, 4),
                child: Text('Pause check-ins',
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Hospital, a trip without signal or a holiday? No alerts are sent while paused. Your guardians are told about the pause.',
                  style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 13, height: 1.4),
                ),
              ),
              opt('1 day', now.add(const Duration(days: 1))),
              opt('3 days', now.add(const Duration(days: 3))),
              opt('1 week', now.add(const Duration(days: 7))),
              ListTile(
                leading: const Icon(Icons.calendar_month, color: Color(0xFF9B7FE4)),
                title: const Text('Pick a date…', style: TextStyle(color: Colors.white)),
                onTap: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: now.add(const Duration(days: 1)),
                    firstDate: now,
                    lastDate: now.add(const Duration(days: 30)),
                  );
                  if (d == null || !ctx.mounted) return;
                  final t = await showTimePicker(context: ctx, initialTime: const TimeOfDay(hour: 20, minute: 0));
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx, DateTime(d.year, d.month, d.day, t?.hour ?? 20, t?.minute ?? 0));
                },
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
    if (izbor == null || !context.mounted) return;
    if (!izbor.isAfter(DateTime.now())) {
      _snack(context, 'Pick a time in the future.', false);
      return;
    }
    final ok = await ApiService.pause(izbor);
    if (!context.mounted) return;
    _snack(context, ok ? 'Check-ins paused until ${formatLocal(izbor)}' : 'Could not pause. Try again.', ok);
    if (ok) onChanged();
  }

  Future<void> _sos(BuildContext context) async {
    final potvrda = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        title: const Row(children: [
          Icon(Icons.sos, color: Color(0xFFDC2626)),
          SizedBox(width: 8),
          Text('Send SOS?', style: TextStyle(color: Colors.white)),
        ]),
        content: const Text(
          'All your guardians get an urgent alert with your location and emergency info right now.',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Send SOS'),
          ),
        ],
      ),
    );
    if (potvrda != true || !context.mounted) return;
    _snack(context, 'Sending SOS…', true);
    final n = await ApiService.sos();
    if (!context.mounted) return;
    if (n == null) {
      _snack(context, 'SOS failed. Call 112 if you are in danger.', false);
    } else if (n == 0) {
      _snack(context, 'You have no guardians yet. Call 112 if you are in danger.', false);
    } else {
      _snack(context, 'SOS sent to $n guardian${n == 1 ? '' : 's'}. Check in when you are safe.', true);
      onChanged();
    }
  }

  static void _snack(BuildContext context, String t, bool ok) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(t),
      backgroundColor: ok ? const Color(0xFF1E7E34) : const Color(0xFFFF5E5E),
      behavior: SnackBarBehavior.floating,
    ));
  }
}

/// Traka iznad kruga kad je praćenje pauzirano ili je poslan SOS.
class SafetyBanner extends StatelessWidget {
  final DateTime? pausedUntil;
  final bool sosActive;
  final VoidCallback onChanged;

  const SafetyBanner({super.key, this.pausedUntil, this.sosActive = false, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    if (sosActive) {
      return _okvir(
        color: const Color(0xFFDC2626),
        icon: Icons.sos,
        text: 'SOS sent. Your guardians were alerted. Tap Check in when you are safe.',
      );
    }
    if (pausedUntil == null) return const SizedBox.shrink();
    return _okvir(
      color: const Color(0xFF9B7FE4),
      icon: Icons.pause_circle_filled,
      text: 'Check-ins paused until ${formatLocal(pausedUntil!)}',
      action: TextButton(
        onPressed: () async {
          final ok = await ApiService.resume();
          if (ok) onChanged();
        },
        child: const Text('Resume', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      ),
    );
  }

  Widget _okvir({required Color color, required IconData icon, required String text, Widget? action}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: color.withOpacity(0.15),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(0.5)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.35))),
            if (action != null) action,
          ],
        ),
      ),
    );
  }
}
