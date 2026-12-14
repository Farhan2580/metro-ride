// How a metro service alert looks: a tile in Notices, and the status card at
// the top of Home. Closures, closed stations, changed hours and delays wear
// the amber of the card notices; a note or "running again" stays calm.

import 'package:material_ui/material_ui.dart';

import '../screens/notices_screen.dart';
import '../services/alert_book.dart';
import '../services/service_alerts.dart';
import '../services/timetable.dart';
import '../theme.dart';
import 'motion.dart';

const _ink = Color(0xFF14211D);
const _muted = Color(0xFF4A5752);
const _mist = Color(0xFFD5DDD8);

class _Look {
  final Color fill, edge, disc, icon, text, soft;
  const _Look(this.fill, this.edge, this.disc, this.icon, this.text, this.soft);
}

const _warn = _Look(Color(0xFFFFF6E5), Color(0xFFF1D49A), Color(0xFFFFE3AE), Color(0xFF8A5A00), Color(0xFF5C3D00),
    Color(0xFF6E5420));
const _calm = _Look(Colors.white, _mist, Color(0xFFE3F1EC), brandGreen, _ink, _muted);

_Look _lookOf(AlertKind k) => k == AlertKind.info || k == AlertKind.normal ? _calm : _warn;

IconData alertIcon(AlertKind k) => switch (k) {
      AlertKind.closed => Icons.do_not_disturb_on_outlined,
      AlertKind.stations => Icons.wrong_location_outlined,
      AlertKind.hours => Icons.schedule,
      AlertKind.delay => Icons.hourglass_bottom,
      AlertKind.info => Icons.campaign_outlined,
      AlertKind.normal => Icons.check_circle_outline,
    };

/// One alert in full: what, when, why, and when trains are back.
class ServiceAlertTile extends StatelessWidget {
  final ServiceAlert alert;
  final DateTime now;
  final bool dimmed;
  const ServiceAlertTile({super.key, required this.alert, required this.now, this.dimmed = false});

  @override
  Widget build(BuildContext context) {
    final a = alert;
    final look = _lookOf(a.kind);
    final lines = <String>[
      if (a.body.isNotEmpty) a.body,
      if (a.kind == AlertKind.stations && a.stationNames.isNotEmpty) 'Closed: ${a.stationNames.join(', ')}',
    ];
    return Opacity(
      opacity: dimmed ? 0.62 : 1,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 16, 16),
        decoration: BoxDecoration(
          color: look.fill,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: look.edge),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: look.disc, shape: BoxShape.circle),
              child: Icon(alertIcon(a.kind), size: 21, color: look.icon),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 2),
                  Text(a.title,
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: look.text, height: 1.3)),
                  const SizedBox(height: 3),
                  Text(whenText(a, now),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: look.icon, height: 1.35)),
                  for (final l in lines) ...[
                    const SizedBox(height: 4),
                    Text(l, style: TextStyle(fontSize: 13.5, color: look.soft, height: 1.45)),
                  ],
                  if (a.back != null) ...[
                    const SizedBox(height: 6),
                    Text('Trains back ${a.back}.',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: look.text, height: 1.4)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// No alert: say so, with today's first and last trains.
class RunningAsUsual extends StatelessWidget {
  final DateTime now;
  const RunningAsUsual({super.key, required this.now});

  @override
  Widget build(BuildContext context) {
    final t = Timetable.forDay(dhakaWall(now));
    final first = (t.firstSouth < t.firstNorth ? t.firstSouth : t.firstNorth).round();
    final last = (t.lastSouth > t.lastNorth ? t.lastSouth : t.lastNorth).round();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _mist),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(color: Color(0xFFE3F1EC), shape: BoxShape.circle),
            child: const Icon(Icons.check_circle_outline, size: 21, color: brandGreen),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Trains are running as usual today',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: _ink, height: 1.3)),
                const SizedBox(height: 3),
                Text('First train ${clockText(first)}, last ${clockText(last)}',
                    style: const TextStyle(fontSize: 13.5, color: _muted, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Which alert Home leads with: one that is on before one that is coming,
/// and a closure before anything milder.
ServiceAlert? leadingAlert(List<ServiceAlert> alerts, DateTime now) {
  if (alerts.isEmpty) return null;
  const weight = {
    AlertKind.closed: 0,
    AlertKind.stations: 1,
    AlertKind.delay: 2,
    AlertKind.hours: 3,
    AlertKind.info: 4,
    AlertKind.normal: 5,
  };
  final sorted = [...alerts]..sort((a, b) {
      final on = (b.coversAt(now) ? 1 : 0) - (a.coversAt(now) ? 1 : 0);
      return on != 0 ? on : weight[a.kind]!.compareTo(weight[b.kind]!);
    });
  return sorted.first;
}

/// The status card under Home's header, while something is on or coming.
/// Tapping it opens Notices.
class ServiceStatusCard extends StatelessWidget {
  const ServiceStatusCard({super.key});

  @override
  Widget build(BuildContext context) {
    final book = AlertBook.instance;
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final now = book.clock();
        final alerts = book.current(now);
        final lead = leadingAlert(alerts, now);
        return AnimatedSize(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: lead == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _StatusCard(alert: lead, more: alerts.length - 1, now: now),
                ),
        );
      },
    );
  }
}

class _StatusCard extends StatelessWidget {
  final ServiceAlert alert;
  final int more;
  final DateTime now;
  const _StatusCard({required this.alert, required this.more, required this.now});

  @override
  Widget build(BuildContext context) {
    final look = _lookOf(alert.kind);
    final note = [
      whenText(alert, now),
      if (more > 0) more == 1 ? '1 more notice' : '$more more notices',
    ].join('. ');
    return Pressable(
      child: Material(
        color: look.fill,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: look.edge)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => NoticesScreen.open(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: look.disc, shape: BoxShape.circle),
                  child: Icon(alertIcon(alert.kind), size: 20, color: look.icon),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(alert.title,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: look.text, height: 1.3)),
                      const SizedBox(height: 2),
                      Text(note, style: TextStyle(fontSize: 12.5, color: look.soft, height: 1.35)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: look.icon),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
