import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/api_service.dart';
import 'invite_dialog.dart';

/// Podsjetnik za korisnike koji nisu povezani ni s kim (nemaju skrbnika i nikoga ne čuvaju):
/// iskoči pri otvaranju aplikacije, najviše jednom u 2 dana, dok se ne povežu ili ne pošalju pozivnicu.
class ConnectPrompt {
  static const _key = 'connect_prompt_at';
  static bool _shownThisSession = false;

  static Future<void> maybeShow(BuildContext context, {required bool connected, VoidCallback? onSent}) async {
    if (connected || _shownThisSession) return;
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getInt(_key) ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - last < const Duration(days: 2).inMilliseconds) return;

    // već poslana pozivnica koja čeka odgovor: ne gnjavi
    try {
      final sent = await ApiService.fetchSentInvites();
      if (sent.any((i) => (i['status']?.toString() ?? 'pending') == 'pending')) return;
    } catch (_) {}

    // pričekaj da se ekran smiri; ne prikazuj preko drugog dijaloga
    await Future.delayed(const Duration(seconds: 2));
    if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) return;

    _shownThisSession = true;
    await prefs.setInt(_key, DateTime.now().millisecondsSinceEpoch);
    if (!context.mounted) return;

    final role = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1A1035),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.diversity_3, color: Color(0xFF9B7FE4), size: 40),
              const SizedBox(height: 10),
              const Text('Connect with someone',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(
                'LastWish only works when you are connected. Add a guardian who gets alerted if you don\'t check in, '
                'or add someone you want to look after.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 20),
              _option(ctx, Icons.shield_outlined, 'Add a guardian', 'Someone who looks after me', 'guardian'),
              const SizedBox(height: 10),
              _option(ctx, Icons.favorite_border, 'Protect someone', 'A parent, partner or friend I look after', 'protected'),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Later', style: TextStyle(color: Colors.white.withOpacity(0.5))),
              ),
            ],
          ),
        ),
      ),
    );
    if (role == null || !context.mounted) return;
    final ok = await showInviteDialog(context, role: role);
    if (ok == true) {
      onSent?.call();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Invitation sent'),
          backgroundColor: Color(0xFF1E7E34),
          behavior: SnackBarBehavior.floating,
        ));
      }
    }
  }

  static Widget _option(BuildContext ctx, IconData icon, String title, String sub, String role) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.pop(ctx, role),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF9B7FE4).withOpacity(0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF9B7FE4).withOpacity(0.4)),
        ),
        child: Row(children: [
          Icon(icon, color: const Color(0xFF9B7FE4), size: 28),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(sub, style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 13)),
            ]),
          ),
          const Icon(Icons.chevron_right, color: Colors.white54),
        ]),
      ),
    );
  }
}
