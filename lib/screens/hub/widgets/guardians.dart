import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../services/api_service.dart';

class GuardiansWidget extends StatelessWidget {
  final List<Map<String, dynamic>>? guardians;
  final VoidCallback? onInviteGuardian;
  final void Function(Map<String, dynamic>)? onRemoveGuardian;

  /// 0 = svi skrbnici odjednom, inače sljedeći svakih N minuta (redoslijed s popisa)
  final int escalationMinutes;
  final VoidCallback? onChanged;

  const GuardiansWidget({
    super.key,
    this.guardians,
    this.onInviteGuardian,
    this.onRemoveGuardian,
    this.escalationMinutes = 0,
    this.onChanged,
  });

  static const Map<int, String> _opcije = {
    0: 'All guardians at once',
    15: 'One by one, every 15 min',
    30: 'One by one, every 30 min',
    60: 'One by one, every hour',
    120: 'One by one, every 2 hours',
  };

  Future<void> _move(List<Map<String, dynamic>> list, int from, int to) async {
    if (to < 0 || to >= list.length) return;
    final ids = list.map((g) => (g['relationship_id'] as num).toInt()).toList();
    final id = ids.removeAt(from);
    ids.insert(to, id);
    if (await ApiService.saveGuardianOrder(ids)) onChanged?.call();
  }

  Widget _alertOrder(BuildContext context) {
    final v = _opcije.containsKey(escalationMinutes) ? escalationMinutes : 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('If you miss a check-in, alert:',
              style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 12.5)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.07),
              borderRadius: BorderRadius.circular(12),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: v,
                isExpanded: true,
                dropdownColor: const Color(0xFF2A1F50),
                style: const TextStyle(color: Colors.white, fontSize: 13.5),
                iconEnabledColor: Colors.white70,
                items: _opcije.entries
                    .map((e) => DropdownMenuItem<int>(value: e.key, child: Text(e.value)))
                    .toList(),
                onChanged: (n) async {
                  if (n == null || n == v) return;
                  if (await ApiService.saveEscalation(n)) onChanged?.call();
                },
              ),
            ),
          ),
          if (v > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Guardian #1 is alerted first. If nobody taps "I\'m handling it", the next one is alerted. Use the arrows to change the order.',
                style: TextStyle(color: Colors.white.withOpacity(0.45), fontSize: 11.5, height: 1.35),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = guardians ?? [];
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.shield_outlined, color: Colors.white, size: 22),
              const SizedBox(width: 8),
              const Text(
                'Your guardians',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (list.length >= 2) _alertOrder(context),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No guardians yet',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.5),
                  fontSize: 13,
                ),
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.07),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < list.length; i++)
                    _GuardianRow(
                      guardian: list[i],
                      onRemove: onRemoveGuardian,
                      redniBroj: list.length >= 2 && escalationMinutes > 0 ? i + 1 : null,
                      onUp: i > 0 ? () => _move(list, i, i - 1) : null,
                      onDown: i < list.length - 1 ? () => _move(list, i, i + 1) : null,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _GuardianRow extends StatefulWidget {
  final Map<String, dynamic> guardian;
  final void Function(Map<String, dynamic>)? onRemove;
  final int? redniBroj;
  final VoidCallback? onUp;
  final VoidCallback? onDown;

  const _GuardianRow({required this.guardian, this.onRemove, this.redniBroj, this.onUp, this.onDown});

  @override
  State<_GuardianRow> createState() => _GuardianRowState();
}

class _GuardianRowState extends State<_GuardianRow> {
  bool _removing = false;

  Future<void> _confirm() async {
    final name = widget.guardian['name'] ?? 'this guardian';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF2A1F50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Remove guardian',
            style: TextStyle(color: Colors.white, fontSize: 16)),
        content: Text(
          'Remove $name from your guardians?',
          style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove',
                style: TextStyle(color: Color(0xFFFF5E5E))),
          ),
        ],
      ),
    );
    if (confirmed == true && widget.onRemove != null) {
      setState(() => _removing = true);
      widget.onRemove!(widget.guardian);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.guardian['name'] ?? '-';
    final phone = widget.guardian['phone'] ?? '';
    final email = widget.guardian['email'] ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (widget.redniBroj != null) ...[
                Container(
                  width: 22, height: 22,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: Color(0xFF9B7FE4), shape: BoxShape.circle),
                  child: Text('${widget.redniBroj}', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 8),
              ] else ...[
                Icon(Icons.person_outline, size: 16, color: Colors.white60),
                const SizedBox(width: 6),
              ],
              Flexible(child: Text(name, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500))),
              if (phone.isNotEmpty) ...[
                const SizedBox(width: 8),
                Icon(Icons.phone_android, size: 15, color: Colors.white),
                const SizedBox(width: 2),
                Text(phone, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ],
              if (widget.redniBroj != null) ...[
                const Spacer(),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.arrow_upward, size: 18, color: widget.onUp != null ? Colors.white70 : Colors.white24),
                  onPressed: widget.onUp,
                  tooltip: 'Move up',
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.arrow_downward, size: 18, color: widget.onDown != null ? Colors.white70 : Colors.white24),
                  onPressed: widget.onDown,
                  tooltip: 'Move down',
                ),
              ],
            ],
          ),
          if (email.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.check_box_outlined, size: 14, color: Colors.white54),
                const SizedBox(width: 4),
                Text(email, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.blueGrey.shade800,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text('Guardian', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 12),
              if (phone.isNotEmpty) ...[  
                OutlinedButton.icon(
                  onPressed: () async {
                    final uri = Uri.parse('tel:$phone');
                    if (await canLaunchUrl(uri)) launchUrl(uri);
                  },
                  icon: const Icon(Icons.phone_outlined, size: 14),
                  label: const Text('Call'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF5BFF6A),
                    side: BorderSide(color: const Color(0xFF5BFF6A).withOpacity(0.4)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    textStyle: const TextStyle(fontSize: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              const Spacer(),
              Material(
                color: Colors.red.withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  onTap: _removing ? null : _confirm,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.red.withOpacity(0.35)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _removing
                            ? const SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(strokeWidth: 1.5, color: Color(0xFFFF5E5E)),
                              )
                            : const Icon(Icons.close, size: 13, color: Color(0xFFFF5E5E)),
                        const SizedBox(width: 5),
                        const Text('Remove',
                            style: TextStyle(color: Color(0xFFFF5E5E), fontSize: 11, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
