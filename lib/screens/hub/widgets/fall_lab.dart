import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Testni način detekcije pada: snimi 20 s akcelerometra za odabrani scenarij,
/// pokaže bi li alarm okinuo i pošalje mjerenje na server (za podešavanje pragova).
/// Otključava se sa 7 dodira na naslov "Fall detection".
class FallLabPage extends StatefulWidget {
  const FallLabPage({super.key});

  static const unlockKey = 'fall_lab';

  @override
  State<FallLabPage> createState() => _FallLabPageState();
}

class _FallLabPageState extends State<FallLabPage> {
  static const _ch = MethodChannel('lastwish/fall');

  static const _scenariji = [
    ('pad_naprijed_dzep', 'Pad naprijed – mob u džepu', true),
    ('pad_strana_dzep', 'Pad u stranu – mob u džepu', true),
    ('pad_unatrag_dzep', 'Pad unatrag – mob u džepu', true),
    ('pad_ruka', 'Pad – mob u ruci', true),
    ('pad_torba', 'Pad – mob u torbi / jakni', true),
    ('sjedanje', 'Naglo sjedanje (stolica, krevet)', false),
    ('podizanje_stol', 'Podizanje mobitela sa stola', false),
    ('spustanje_stol', 'Spuštanje / lupanje mobitelom o stol', false),
    ('ispao_iz_ruke', 'Mob ispao iz ruke na pod', false),
    ('hodanje', 'Hodanje, stepenice, trčanje', false),
  ];

  String? _odabran;
  int _preostalo = 0;
  Timer? _timer;
  Map<String, dynamic>? _rez;
  final List<Map<String, dynamic>> _povijest = [];

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    if (_odabran == null) return;
    setState(() { _rez = null; _preostalo = 25; });
    try {
      await _ch.invokeMethod('measure', {'scenario': _odabran});
    } catch (e) {
      setState(() => _preostalo = 0);
      return;
    }
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) async {
      if (!mounted) return;
      if (_preostalo > 0) setState(() => _preostalo--);
      if (_preostalo <= 3) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
        final s = prefs.getString('fall_measure_result');
        if (s != null) {
          t.cancel();
          final r = jsonDecode(s) as Map<String, dynamic>;
          setState(() { _rez = r; _preostalo = 0; _povijest.insert(0, r); });
        } else if (_preostalo == 0 && t.tick > 40) {
          t.cancel();
          setState(() => _rez = {'greska': 'Nema rezultata. Pokušaj ponovno.'});
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final mjeri = _preostalo > 0;
    return Scaffold(
      backgroundColor: const Color(0xFF120A26),
      appBar: AppBar(backgroundColor: const Color(0xFF1A1035), foregroundColor: Colors.white, title: const Text('Mjerenje pada')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(
          '1. Odaberi scenarij.\n2. Klikni Start (kratka vibracija).\n3. Stavi mobitel kamo treba i izvedi scenarij, pa ostani mirno ležati par sekundi.\n'
          '4. Nakon 20 s dvije vibracije: mjerenje je gotovo i šalje se na server.\n\nZa vrijeme mjerenja alarm se ne pali. Padaj na madrac ili krevet!',
          style: TextStyle(color: Colors.white.withOpacity(0.75), height: 1.45),
        ),
        const SizedBox(height: 12),
        ..._scenariji.map((s) => RadioListTile<String>(
              value: s.$1,
              groupValue: _odabran,
              onChanged: mjeri ? null : (v) => setState(() => _odabran = v),
              activeColor: const Color(0xFF4ADE80),
              dense: true,
              title: Text(s.$2, style: const TextStyle(color: Colors.white)),
              subtitle: Text(s.$3 ? 'treba okinuti' : 'ne smije okinuti',
                  style: TextStyle(color: s.$3 ? const Color(0xFFFF8A8A) : const Color(0xFF86EFAC), fontSize: 12)),
            )),
        const SizedBox(height: 12),
        SizedBox(
          height: 54,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: (_odabran == null || mjeri) ? null : _start,
            child: Text(mjeri ? (_preostalo > 5 ? 'Snima… ${_preostalo - 5} s' : 'Obrađuje…') : 'Start (20 s)',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          ),
        ),
        if (_rez != null) ...[const SizedBox(height: 16), _kartica(_rez!)],
        if (_povijest.length > 1) ...[
          const SizedBox(height: 20),
          const Text('Ranija mjerenja', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
          ..._povijest.skip(1).map((r) => Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${r['would_trigger'] == true ? '🔴 OKINUO' : '⚪ nije'} · ${_naziv(r['scenario'])}',
                    style: const TextStyle(color: Colors.white60)),
              )),
        ],
      ]),
    );
  }

  String _naziv(dynamic k) => _scenariji.firstWhere((s) => s.$1 == k, orElse: () => (k.toString(), k.toString(), false)).$2;

  Widget _kartica(Map<String, dynamic> r) {
    if (r['greska'] != null) return Text(r['greska'], style: const TextStyle(color: Color(0xFFFF8A8A)));
    final okinuo = r['would_trigger'] == true;
    final s = (r['summary'] as Map?) ?? {};
    final evs = (r['events'] as List?) ?? [];
    final txt = TextStyle(color: Colors.white.withOpacity(0.8), fontSize: 13, height: 1.5);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: (okinuo ? const Color(0xFFDC2626) : const Color(0xFF16A34A)).withOpacity(0.15),
        border: Border.all(color: okinuo ? const Color(0xFFDC2626) : const Color(0xFF16A34A)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(okinuo ? '🔴 Alarm BI OKINUO' : '⚪ Alarm NE bi okinuo',
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(_naziv(r['scenario']), style: txt),
        const SizedBox(height: 8),
        Text('Najniže: ${s['min_g']} g · najjači udarac: ${s['peak_g']} g\n'
            'Najdulji slobodni pad: ${s['ff_longest_ms']} ms · uzoraka: ${s['samples']} (${s['hz']} Hz)', style: txt),
        ...evs.map((e) => Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                  '• ${(e['at_ms'] / 1000).toStringAsFixed(1)} s: pad ${e['ff_ms']} ms (min ${e['ff_min_g']} g), udarac ${e['peak_g']} g, '
                  'kut ${e['angle']}°, mirovanje sd ${e['still_sd']} → ${e['reason']}',
                  style: txt),
            )),
        if (evs.isEmpty) Text('Nije bilo kandidata za pad (nema dovoljnog slobodnog pada + udarca).', style: txt),
        const SizedBox(height: 6),
        Text(r['uploaded'] == true ? '✓ Spremljeno na server' : '⚠ Nije poslano na server',
            style: TextStyle(color: r['uploaded'] == true ? const Color(0xFF86EFAC) : const Color(0xFFFCA5A5), fontSize: 12)),
      ]),
    );
  }
}
