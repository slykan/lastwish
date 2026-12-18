import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../services/api_service.dart';

class PeopleYouProtect extends StatelessWidget {
  final List<Map<String, dynamic>>? protectedPeople;
  final VoidCallback? onAddProtected;
  final Future<void> Function(Map<String, dynamic> person)? onRemind;
  final Future<void> Function(Map<String, dynamic> person)? onRemove;
  final Future<void> Function(Map<String, dynamic> person)? onLocate;

  const PeopleYouProtect({
    super.key,
    this.protectedPeople,
    this.onAddProtected,
    this.onRemind,
    this.onRemove,
    this.onLocate,
  });

  @override
  Widget build(BuildContext context) {
    final people = protectedPeople ?? [];

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.shield, size: 20, color: Colors.white70),
              SizedBox(width: 8),
              Text(
                'People you protect',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (people.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No protected people yet',
                style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 13),
              ),
            )
          else
            Column(
              children: people
                  .map((person) => _PersonCard(
                        key: ValueKey(person['id'] ?? person['relationship_id']),
                        person: person,
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          fullscreenDialog: true,
                          builder: (_) => _PersonDetailScreen(
                            person: person,
                            onRemind: onRemind,
                            onRemove: onRemove,
                            onLocate: onLocate,
                          ),
                        )),
                      ))
                  .toList(),
            ),
        ],
      ),
    );
  }
}

// ───────────────────────── shared helpers ─────────────────────────

String _formatTime(int seconds) {
  if (seconds <= 0) return '0s';
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  if (h > 0) return '${h}h ${m.toString().padLeft(2, '0')}m ${s.toString().padLeft(2, '0')}s';
  if (m > 0) return '${m}m ${s.toString().padLeft(2, '0')}s';
  return '${s}s';
}

/// Live countdown for one protected person (remaining seconds → progress).
mixin _Countdown<T extends StatefulWidget> on State<T> {
  Timer? _ticker;
  int _remainingSeconds = 0;
  int _maxSeconds = 0;

  void startCountdown(Map<String, dynamic> person) {
    _remainingSeconds = ((person['remaining_seconds'] ?? 0) as num).toInt();
    final aliveH = (person['alive_interval_hours'] ?? 24) as num;
    _maxSeconds = (aliveH * 3600).toInt();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_remainingSeconds > 0) _remainingSeconds--;
      });
    });
  }

  double get progress => _maxSeconds > 0 ? (_remainingSeconds / _maxSeconds).clamp(0.0, 1.0) : 0.0;
  bool get isOverdue => _remainingSeconds <= 0;

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}

Color _statusColor(String status, bool overdue) {
  final s = status.toUpperCase();
  if (s == 'PAUSED') return const Color(0xFF9B7FE4);
  if (s == 'SOS' || s == 'ALERT' || overdue) return const Color(0xFFFF5E5E);
  if (s == 'GRACE') return const Color(0xFFFFC857);
  return const Color(0xFF5BFF6A);
}

class _ProgressBlock extends StatelessWidget {
  final double progress;
  final int remaining;
  final bool overdue;
  final bool grace;

  const _ProgressBlock({
    required this.progress,
    required this.remaining,
    required this.overdue,
    required this.grace,
  });

  @override
  Widget build(BuildContext context) {
    final progressColor = Color.lerp(const Color(0xFFFF5E5E), const Color(0xFF5BFF6A), progress)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              overdue ? 'Overdue' : 'Remaining: ${_formatTime(remaining)}',
              style: TextStyle(
                color: overdue
                    ? const Color(0xFFFF5E5E)
                    : grace
                        ? const Color(0xFFFFC857)
                        : Colors.white.withOpacity(0.7),
                fontSize: 11,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
            Text(
              '${(progress * 100).toInt()}%',
              style: TextStyle(
                color: progressColor,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 7,
            child: Stack(
              children: [
                Container(color: Colors.white.withOpacity(0.12)),
                FractionallySizedBox(
                  widthFactor: progress,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFFFF5E5E), Color(0xFFFFC857), Color(0xFF5BFF6A)],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── compact card in the list ─────────────────────────

class _PersonCard extends StatefulWidget {
  final Map<String, dynamic> person;
  final VoidCallback onTap;

  const _PersonCard({super.key, required this.person, required this.onTap});

  @override
  State<_PersonCard> createState() => _PersonCardState();
}

class _PersonCardState extends State<_PersonCard> with _Countdown {
  @override
  void initState() {
    super.initState();
    startCountdown(widget.person);
  }

  @override
  void didUpdateWidget(_PersonCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.person['remaining_seconds'] != oldWidget.person['remaining_seconds']) {
      startCountdown(widget.person);
    }
  }

  @override
  Widget build(BuildContext context) {
    final person = widget.person;
    final name = (person['name'] ?? 'Unknown').toString();
    final lastCheckIn = person['last_checkin_time'] ?? 'Never';
    final status = (person['status'] ?? 'Unknown').toString();
    final color = _statusColor(status, isOverdue);
    final isAlert = color == const Color(0xFFFF5E5E);
    final isGrace = status.toUpperCase() == 'GRACE' && !isOverdue;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isAlert || isGrace ? color.withOpacity(0.08) : Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isAlert || isGrace ? color.withOpacity(0.3) : Colors.white.withOpacity(0.15)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name.toUpperCase(),
                            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Last check-in: $lastCheckIn',
                            style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: color.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        status.toUpperCase(),
                        style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.map_outlined, size: 18, color: Colors.white54),
                  ],
                ),
                const SizedBox(height: 10),
                _ProgressBlock(progress: progress, remaining: _remainingSeconds, overdue: isOverdue, grace: isGrace),
                SafetyInfo(person: person, overdue: isOverdue),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── fullscreen map with actions ─────────────────────────

class _PersonDetailScreen extends StatefulWidget {
  final Map<String, dynamic> person;
  final Future<void> Function(Map<String, dynamic> person)? onRemind;
  final Future<void> Function(Map<String, dynamic> person)? onRemove;
  final Future<void> Function(Map<String, dynamic> person)? onLocate;

  const _PersonDetailScreen({
    required this.person,
    this.onRemind,
    this.onRemove,
    this.onLocate,
  });

  @override
  State<_PersonDetailScreen> createState() => _PersonDetailScreenState();
}

class _PersonDetailScreenState extends State<_PersonDetailScreen> with _Countdown {
  static const _fallbackCenter = LatLng(45.1, 15.2); // Hrvatska, dok nema lokacije

  final MapController _map = MapController();
  late Map<String, dynamic> _person;
  LatLng? _current; // zadnja poznata lokacija
  LatLng? _selected; // odabrana točka iz povijesti
  int? _selectedIdx;

  bool _ringing = false;
  bool _locating = false;
  bool _reminding = false;

  bool _showHistory = false;
  bool _showMedical = false;
  bool _loadingHistory = false;
  List<dynamic> _history = [];
  final List<Timer> _refreshTimers = [];

  @override
  void initState() {
    super.initState();
    _person = Map<String, dynamic>.from(widget.person);
    _current = _pointOf(_person);
    startCountdown(_person);
  }

  @override
  void dispose() {
    for (final t in _refreshTimers) {
      t.cancel();
    }
    super.dispose();
  }

  LatLng? _pointOf(Map<String, dynamic> p) {
    final lat = double.tryParse(p['latitude']?.toString() ?? '');
    final lng = double.tryParse(p['longitude']?.toString() ?? '');
    return lat != null && lng != null ? LatLng(lat, lng) : null;
  }

  int? get _id => (_person['id'] as num?)?.toInt();

  void _snack(String text, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: color,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
    ));
  }

  /// Svježi podaci o osobi (lokacija, status, preostalo vrijeme).
  Future<void> _refresh() async {
    final list = await ApiService.fetchProtectedPeople();
    if (!mounted) return;
    final fresh = list.cast<Map<String, dynamic>?>().firstWhere(
          (p) => p != null && (p['id'] as num?)?.toInt() == _id,
          orElse: () => null,
        );
    if (fresh == null) return;
    final point = _pointOf(fresh);
    final moved = point != null && point != _current;
    setState(() {
      _person = Map<String, dynamic>.from(fresh);
      _current = point ?? _current;
    });
    startCountdown(_person);
    if (moved && _selected == null) _map.move(point, 15);
  }

  Future<void> _ring() async {
    final id = _id;
    if (id == null || _ringing) return;
    setState(() => _ringing = true);
    final result = await ApiService.ringProtected(id);
    if (!mounted) return;
    setState(() => _ringing = false);
    final ok = result['success'] == true;
    _snack(ok ? 'Ring signal sent!' : (result['message'] ?? 'Failed to send ring.').toString(),
        ok ? const Color(0xFF9B7FE4) : Colors.red.shade700);
  }

  Future<void> _call() async {
    final phone = _person['phone']?.toString() ?? '';
    if (phone.isEmpty) {
      _snack('No phone number for this person.', Colors.white24);
      return;
    }
    final uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _locate() async {
    if (_locating || widget.onLocate == null) return;
    setState(() => _locating = true);
    try {
      await widget.onLocate!(_person);
      if (!mounted) return;
      _snack('Location request sent', const Color(0xFF1E7E34));
      // Uređaj osobe treba par sekundi da pošalje novu lokaciju.
      for (final s in [6, 15, 30]) {
        _refreshTimers.add(Timer(Duration(seconds: s), () {
          if (mounted) _refresh();
        }));
      }
    } catch (_) {
      if (mounted) _snack('Failed to send location request', Colors.red.shade700);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _remind() async {
    if (_reminding || widget.onRemind == null) return;
    setState(() => _reminding = true);
    try {
      await widget.onRemind!(_person);
    } finally {
      if (mounted) setState(() => _reminding = false);
    }
  }

  Future<void> _remove() async {
    if (widget.onRemove == null) return;
    final name = _person['name'] ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF2A1F50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Remove person', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: Text(
          'Remove $name from your protection?',
          style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove', style: TextStyle(color: Color(0xFFFF5E5E))),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.onRemove!(_person);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _toggleHistory() async {
    setState(() {
      _showHistory = !_showHistory;
      if (_showHistory) _showMedical = false;
    });
    final id = _id;
    if (_showHistory && _history.isEmpty && id != null) {
      setState(() => _loadingHistory = true);
      try {
        final data = await ApiService.fetchCheckinHistory(id);
        if (mounted) setState(() => _history = data);
      } finally {
        if (mounted) setState(() => _loadingHistory = false);
      }
    }
  }

  void _selectHistory(int idx, LatLng point) {
    setState(() {
      _selectedIdx = idx;
      _selected = point;
    });
    _map.move(point, 15);
  }

  void _backToCurrent() {
    setState(() {
      _selectedIdx = null;
      _selected = null;
    });
    if (_current != null) _map.move(_current!, 15);
  }

  void _zoomBy(double delta) {
    final camera = _map.camera;
    _map.move(camera.center, (camera.zoom + delta).clamp(3.0, 18.0));
  }

  @override
  Widget build(BuildContext context) {
    final name = (_person['name'] ?? 'Unknown').toString();
    final status = (_person['status'] ?? 'Unknown').toString();
    final lastCheckIn = _person['last_checkin_time'] ?? 'Never';
    final color = _statusColor(status, isOverdue);
    final isGrace = status.toUpperCase() == 'GRACE' && !isOverdue;
    final phone = _person['phone']?.toString() ?? '';
    final bloodType = _person['blood_type']?.toString() ?? '';
    final allergies = _person['allergies']?.toString() ?? '';
    final medications = _person['medications']?.toString() ?? '';
    final emergencyNote = _person['emergency_note']?.toString() ?? '';
    final hasMedical = [phone, bloodType, allergies, medications, emergencyNote].any((v) => v.isNotEmpty);

    return Scaffold(
      backgroundColor: const Color(0xFF1A1330),
      body: Stack(
        children: [
          // ── Karta ──
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _current ?? _fallbackCenter,
              initialZoom: _current != null ? 15 : 6,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.onclick.lastwish',
              ),
              MarkerLayer(
                markers: [
                  if (_selected != null)
                    Marker(
                      point: _selected!,
                      width: 30,
                      height: 30,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFC857),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                        child: const Icon(Icons.history, size: 16, color: Colors.black87),
                      ),
                    ),
                  if (_current != null)
                    Marker(
                      point: _current!,
                      width: 54,
                      height: 68,
                      child: _buildPersonMarker(name, size: 46),
                    ),
                ],
              ),
            ],
          ),

          if (_current == null)
            Center(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 40),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.6),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text(
                  'No location yet.\nTap Locate to request it.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ),
            ),

          // ── Gore: zatvori, ime, status, progress ──
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Container(
                padding: const EdgeInsets.fromLTRB(6, 6, 14, 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1330).withOpacity(0.88),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: color.withOpacity(0.35)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.white),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Last check-in: $lastCheckIn',
                                style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: color.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            status.toUpperCase(),
                            style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: _ProgressBlock(
                        progress: progress,
                        remaining: _remainingSeconds,
                        overdue: isOverdue,
                        grace: isGrace,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // ── Desno: zoom + povratak na trenutnu lokaciju ──
          Positioned(
            right: 14,
            top: MediaQuery.of(context).padding.top + 150,
            child: Column(
              children: [
                _MapIconButton(icon: Icons.add, onTap: () => _zoomBy(1)),
                const SizedBox(height: 8),
                _MapIconButton(icon: Icons.remove, onTap: () => _zoomBy(-1)),
                if (_current != null) ...[
                  const SizedBox(height: 8),
                  _MapIconButton(icon: Icons.my_location, onTap: _backToCurrent),
                ],
              ],
            ),
          ),

          // ── Dolje: chipovi, overlay, 4 gumba, Remove ──
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_showHistory) _historyOverlay(context),
                    if (_showMedical && hasMedical)
                      _overlayBox(
                        context,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (phone.isNotEmpty)
                              _MedRow(icon: Icons.phone_outlined, label: 'Phone', value: phone, isPhone: true),
                            if (bloodType.isNotEmpty)
                              _MedRow(icon: Icons.bloodtype_outlined, label: 'Blood type', value: bloodType),
                            if (allergies.isNotEmpty)
                              _MedRow(icon: Icons.warning_amber_outlined, label: 'Allergies', value: allergies),
                            if (medications.isNotEmpty)
                              _MedRow(icon: Icons.medication_outlined, label: 'Medications', value: medications),
                            if (emergencyNote.isNotEmpty)
                              _MedRow(icon: Icons.note_outlined, label: 'Emergency note', value: emergencyNote),
                          ],
                        ),
                      ),
                    Row(
                      children: [
                        _Chip(
                          icon: Icons.history,
                          label: 'Check-in history',
                          open: _showHistory,
                          onTap: _toggleHistory,
                        ),
                        if (hasMedical) ...[
                          const SizedBox(width: 8),
                          _Chip(
                            icon: Icons.medical_information_outlined,
                            label: 'Medical',
                            open: _showMedical,
                            onTap: () => setState(() {
                              _showMedical = !_showMedical;
                              if (_showMedical) _showHistory = false;
                            }),
                          ),
                        ],
                      ],
                    ),
                    SafetyInfo(person: _person, overdue: isOverdue, boxed: true),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1330).withOpacity(0.92),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Colors.white.withOpacity(0.1)),
                      ),
                      child: Row(
                        children: [
                          _ActionButton(
                            icon: Icons.notifications_active_outlined,
                            label: 'Ring',
                            color: const Color(0xFFFFB347),
                            busy: _ringing,
                            onTap: _ring,
                          ),
                          _ActionButton(
                            icon: Icons.phone_outlined,
                            label: 'Call',
                            color: const Color(0xFF5BFF6A),
                            onTap: phone.isNotEmpty ? _call : null,
                          ),
                          _ActionButton(
                            icon: Icons.location_on_outlined,
                            label: 'Locate',
                            color: const Color(0xFF9B7FE4),
                            busy: _locating,
                            onTap: widget.onLocate != null ? _locate : null,
                          ),
                          _ActionButton(
                            icon: Icons.notifications_outlined,
                            label: 'Remind',
                            color: const Color(0xFF7B9FFF),
                            busy: _reminding,
                            onTap: widget.onRemind != null ? _remind : null,
                          ),
                        ],
                      ),
                    ),
                    if (widget.onRemove != null) ...[
                      const SizedBox(height: 14),
                      Center(
                        child: TextButton.icon(
                          onPressed: _remove,
                          icon: const Icon(Icons.person_remove_outlined, size: 15, color: Color(0xFFFF5E5E)),
                          label: const Text(
                            'Remove from protection',
                            style: TextStyle(color: Color(0xFFFF5E5E), fontSize: 12),
                          ),
                          style: TextButton.styleFrom(
                            backgroundColor: Colors.black.withOpacity(0.45),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _overlayBox(BuildContext context, Widget child) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.35),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1330).withOpacity(0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: SingleChildScrollView(child: child),
    );
  }

  Widget _historyOverlay(BuildContext context) {
    if (_loadingHistory) {
      return _overlayBox(
        context,
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Center(
            child: SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white38),
            ),
          ),
        ),
      );
    }
    if (_history.isEmpty) {
      return _overlayBox(
        context,
        Text('No history available', style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 12)),
      );
    }
    final count = _history.length > 30 ? 30 : _history.length;
    return _overlayBox(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(count, (idx) {
          final entry = _history[idx] as Map<String, dynamic>;
          final lat = double.tryParse(entry['lat']?.toString() ?? '');
          final lng = double.tryParse(entry['lng']?.toString() ?? '');
          final location = [entry['city']?.toString() ?? '', entry['country']?.toString() ?? '']
              .where((v) => v.isNotEmpty)
              .join(', ');
          final hasLocation = lat != null && lng != null;
          final selected = _selectedIdx == idx;
          final time = entry['checked_in_at']?.toString() ?? '-';

          return GestureDetector(
            onTap: hasLocation ? () => _selectHistory(idx, LatLng(lat, lng)) : null,
            child: Container(
              margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? const Color(0xFFFFC857).withOpacity(0.15) : Colors.white.withOpacity(0.04),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected ? const Color(0xFFFFC857).withOpacity(0.6) : Colors.white.withOpacity(0.06),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_circle_outline, size: 13, color: const Color(0xFF5BFF6A).withOpacity(0.7)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      location.isNotEmpty ? '$time  ·  $location' : time,
                      style: TextStyle(
                        color: Colors.white.withOpacity(selected ? 0.95 : 0.75),
                        fontSize: 12,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    entry['method']?.toString() ?? '',
                    style: TextStyle(color: Colors.white.withOpacity(0.35), fontSize: 10),
                  ),
                  if (hasLocation) ...[
                    const SizedBox(width: 4),
                    Icon(
                      Icons.location_on_outlined,
                      size: 12,
                      color: selected ? const Color(0xFFFFC857) : Colors.white.withOpacity(0.35),
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool open;
  final VoidCallback onTap;

  const _Chip({required this.icon, required this.label, required this.open, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF1A1330).withOpacity(0.9),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withOpacity(open ? 0.35 : 0.12)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: Colors.white70),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              const SizedBox(width: 2),
              Icon(open ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up, size: 16, color: Colors.white38),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool busy;
  final VoidCallback? onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    this.busy = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null && !busy;
    final c = onTap == null ? Colors.white24 : color;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Material(
          color: c.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: enabled ? onTap : null,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.withOpacity(0.4)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  busy
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: c),
                        )
                      : Icon(icon, size: 18, color: c),
                  const SizedBox(height: 4),
                  Text(label, style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MedRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool isPhone;

  const _MedRow({
    required this.icon,
    required this.label,
    required this.value,
    this.isPhone = false,
  });

  @override
  Widget build(BuildContext context) {
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 13, color: Colors.white38),
        const SizedBox(width: 7),
        Text(
          '$label: ',
          style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 11),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              color: isPhone ? const Color(0xFF7B9FFF) : Colors.white70,
              fontSize: 11,
              decoration: isPhone ? TextDecoration.underline : TextDecoration.none,
              decorationColor: const Color(0xFF7B9FFF),
            ),
          ),
        ),
        if (isPhone)
          const Icon(Icons.call, size: 13, color: Color(0xFF7B9FFF)),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: isPhone
          ? GestureDetector(
              onTap: () => launchUrl(Uri(scheme: 'tel', path: value)),
              child: content,
            )
          : content,
    );
  }
}

Widget _buildPersonMarker(String name, {double size = 38}) {
  final initials = name
      .trim()
      .split(' ')
      .where((w) => w.isNotEmpty)
      .take(2)
      .map((w) => w[0].toUpperCase())
      .join();
  const pinColor = Color(0xFF7B4FD4);
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: pinColor,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(
              color: pinColor.withOpacity(0.5),
              blurRadius: 8,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Center(
          child: Text(
            initials,
            style: TextStyle(
              color: Colors.white,
              fontSize: size * 0.34,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
      CustomPaint(
        size: const Size(12, 8),
        painter: _TrianglePainter(pinColor),
      ),
    ],
  );
}

class _MapIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _MapIconButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withOpacity(0.5),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, color: Colors.white, size: 20),
        ),
      ),
    );
  }
}

class _TrianglePainter extends CustomPainter {
  final Color color;
  const _TrianglePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final path = ui.Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_TrianglePainter old) => old.color != color;
}


// ───────────────────────── SOS / pauza / preuzimam / baterija ─────────────────────────

String _two(int n) => n.toString().padLeft(2, '0');
String _fmtIso(String? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  return '${_two(d.day)}.${_two(d.month)}. ${_two(d.hour)}:${_two(d.minute)}';
}

/// Ispod kartice osobe: SOS, pauza, tko je preuzeo uzbunu, baterija i gumb "I'm handling it".
class SafetyInfo extends StatefulWidget {
  final Map<String, dynamic> person;
  final bool overdue;
  final bool boxed;

  const SafetyInfo({super.key, required this.person, required this.overdue, this.boxed = false});

  @override
  State<SafetyInfo> createState() => _SafetyInfoState();
}

class _SafetyInfoState extends State<SafetyInfo> {
  String? _ackName;
  bool _busy = false;

  @override
  void didUpdateWidget(SafetyInfo old) {
    super.didUpdateWidget(old);
    if (old.person['acknowledged_by'] != widget.person['acknowledged_by']) _ackName = null;
  }

  Future<void> _ack() async {
    final id = (widget.person['id'] as num?)?.toInt();
    if (id == null || _busy) return;
    setState(() => _busy = true);
    final name = await ApiService.acknowledge(id);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (name != null) _ackName = name;
    });
    if (name == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not save. Try again.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.person;
    final status = (p['status'] ?? '').toString().toUpperCase();
    final sos = status == 'SOS';
    final paused = status == 'PAUSED';
    final alarm = sos || status == 'ALERT' || (widget.overdue && !paused);
    final ackBy = _ackName ?? p['acknowledged_by']?.toString();
    final ackMe = _ackName != null || p['acknowledged_by_me'] == true;
    final battery = (p['battery_level'] as num?)?.toInt();
    final charging = p['battery_charging'] == true;

    final rows = <Widget>[];
    void line(IconData icon, Color c, String t) => rows.add(Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            Icon(icon, size: 15, color: c),
            const SizedBox(width: 6),
            Expanded(child: Text(t, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600))),
          ]),
        ));

    if (sos) line(p['sos_reason'] == 'fall' ? Icons.personal_injury : Icons.sos, const Color(0xFFFF5E5E), p['sos_reason'] == 'fall' ? 'Possible fall ${_fmtIso(p['sos_at']?.toString())} – no response, check on them now!' : 'SOS sent ${_fmtIso(p['sos_at']?.toString())} – needs help now!');
    if (paused) line(Icons.pause_circle_outline, const Color(0xFF9B7FE4), 'Check-ins paused until ${_fmtIso(p['paused_until']?.toString())}');
    if (ackBy != null && ackBy.isNotEmpty) {
      line(Icons.handshake_outlined, const Color(0xFF5BFF6A), ackMe ? 'You are handling it' : '$ackBy is handling it');
    }
    if (battery != null) {
      final low = battery <= 15 && !charging;
      line(
        charging ? Icons.battery_charging_full : (low ? Icons.battery_alert : Icons.battery_std),
        low ? const Color(0xFFFFC857) : Colors.white54,
        'Phone battery $battery %${charging ? ' (charging)' : ''} · ${_fmtIso(p['battery_at']?.toString())}',
      );
    }
    if (alarm && (ackBy == null || ackBy.isEmpty)) {
      rows.add(Padding(
        padding: const EdgeInsets.only(top: 10),
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF22A06B),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: _busy ? null : _ack,
            icon: _busy
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.handshake_outlined, size: 18),
            label: const Text("I'm handling it", style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
      ));
    }

    if (rows.isEmpty) return const SizedBox.shrink();
    final content = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: rows);
    if (!widget.boxed) return content;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1330).withOpacity(0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: content,
    );
  }
}
