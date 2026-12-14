// Notices: alerts about your card and tips, each with an icon for its kind,
// and the link to the official Rapid Pass notices.

import 'package:material_ui/material_ui.dart';

import 'package:geolocator/geolocator.dart' show Geolocator;

import '../services/alert_book.dart';
import '../services/app_store.dart';
import '../services/links.dart';
import '../services/service_push.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import '../widgets/service_status.dart';

const _ink = Color(0xFF14211D);
const _muted = Color(0xFF4A5752);
const _mist = Color(0xFFD5DDD8);

enum _Kind { card, tip }

class _Item {
  final _Kind kind;
  final IconData icon;
  final String title;
  final String body;
  const _Item(this.kind, this.icon, this.title, this.body);
}

class NoticesScreen extends StatefulWidget {
  const NoticesScreen({super.key});

  /// Opens Notices as its own page (the bell, the Home card, a notification).
  static Future<void> open(BuildContext context) async {
    // A metro alert tapped while Notices is up leaves the one already open.
    if (_open > 0) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(backgroundColor: const Color(0xFFF4F6F3)),
        body: const NoticesScreen(),
      ),
    ));
  }

  /// How many Notices pages are built now (counted by their state, so a page
  /// torn down without being popped can't leave it stuck).
  static int _open = 0;

  @override
  State<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends State<NoticesScreen> {
  final _book = AlertBook.instance;

  // Whatever shows here has been seen, including alerts that arrive while
  // the page is open (markSeen only notifies when something changed).
  void _seen() => _book.markSeen();

  @override
  void initState() {
    super.initState();
    NoticesScreen._open++;
    _book.addListener(_seen);
    WidgetsBinding.instance.addPostFrameCallback((_) => _seen());
  }

  @override
  void dispose() {
    NoticesScreen._open--;
    _book.removeListener(_seen);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([store, _book]),
      builder: (context, _) {
        final now = _book.clock();
        final current = _book.current(now);
        final earlier = _book.earlier(now);
        final items = <_Item>[
          if (store.pendingRecharge > 0)
            _Item(_Kind.card, Icons.schedule, 'Recharge of Tk ${store.pendingRecharge} is waiting',
                'Tap your card on an AVM at any station to load it.'),
          if (store.shouldWarnLowBalance)
            _Item(_Kind.card, Icons.battery_alert_outlined, 'Balance may run out soon',
                formatDaysLeft(store.ridingDaysLeft())),
          const _Item(_Kind.tip, Icons.contactless_outlined, 'Online recharge needs one AVM tap',
              'After paying on the Rapid Pass site, tap your card on an Add Value Machine at a station.'),
          const _Item(_Kind.tip, Icons.content_copy_outlined, 'Keep a copy of your card record',
              'Card › Copy card record saves your card number and trips, in case you lose the card.'),
          const _Item(_Kind.tip, Icons.picture_as_pdf_outlined, 'Your travel statement',
              'Card › Download statement makes a PDF of every trip Dhaka Metro Ride has read.'),
        ];
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          children: [
            const Text('Notices',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: _ink, letterSpacing: -0.3)),
            const SizedBox(height: 4),
            const Text('Whether the metro is running, your card, and how to ride easier.',
                style: TextStyle(fontSize: 14, color: _muted)),
            const SizedBox(height: 20),
            const _Heading('Metro service'),
            if (current.isEmpty)
              Reveal(once: 'svc-usual', order: 0, child: RunningAsUsual(now: now))
            else
              for (var i = 0; i < current.length; i++)
                Reveal(
                  once: 'svc-${current[i].id}',
                  order: i,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: i == current.length - 1 ? 0 : 12),
                    child: ServiceAlertTile(alert: current[i], now: now),
                  ),
                ),
            const SizedBox(height: 12),
            Reveal(once: 'svc-switch', order: current.length + 1, child: _AlertsSwitch(on: _book.enabled)),
            if (earlier.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text('Earlier', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _muted)),
              const SizedBox(height: 10),
              for (final a in earlier)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ServiceAlertTile(alert: a, now: now, dimmed: true),
                ),
            ],
            const SizedBox(height: 26),
            const _Heading('Your card and tips'),
            for (var i = 0; i < items.length; i++)
              Reveal(
                once: 'notice-${items[i].title}',
                order: current.length + 2 + i,
                child: Padding(padding: const EdgeInsets.only(bottom: 12), child: _NoticeCard(items[i])),
              ),
            const SizedBox(height: 6),
            Reveal(
              once: 'notice-official',
              order: current.length + 2 + items.length,
              child: Pressable(
                child: Material(
                  color: const Color(0xFFE7F3EE),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => openLink(context, Links.rapidPass),
                    child: const Padding(
                      padding: EdgeInsets.fromLTRB(16, 16, 16, 16),
                      child: Row(
                        children: [
                          Icon(Icons.campaign_outlined, color: brandGreen),
                          SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Official Rapid Pass notices',
                                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
                                SizedBox(height: 2),
                                Text('Opens the Rapid Pass website', style: TextStyle(fontSize: 13, color: _muted)),
                              ],
                            ),
                          ),
                          Icon(Icons.open_in_new, size: 20, color: brandGreen),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;
  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
      );
}

/// "Metro alerts" on or off, and what to do if the phone blocks them.
class _AlertsSwitch extends StatelessWidget {
  final bool on;
  const _AlertsSwitch({required this.on});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _mist),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.notifications_active_outlined, color: brandGreen),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Metro alerts', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
                    SizedBox(height: 2),
                    Text('A notification when the metro is closed or its hours change',
                        style: TextStyle(fontSize: 13, color: _muted, height: 1.35)),
                  ],
                ),
              ),
              Switch(value: on, onChanged: ServicePush.setEnabled),
            ],
          ),
          ValueListenableBuilder<bool?>(
            valueListenable: ServicePush.allowed,
            builder: (context, allowed, _) => allowed != false || !on
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.fromLTRB(38, 6, 6, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Notifications are off for Dhaka Metro Ride in phone settings.',
                            style: TextStyle(fontSize: 13, color: Color(0xFF9A3412), height: 1.4)),
                        TextButton(
                          onPressed: Geolocator.openAppSettings,
                          style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                          child: const Text('Open settings'),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  final _Item item;
  const _NoticeCard(this.item);

  @override
  Widget build(BuildContext context) {
    final forCard = item.kind == _Kind.card;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 16),
      decoration: BoxDecoration(
        color: forCard ? const Color(0xFFFFF6E5) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: forCard ? const Color(0xFFF1D49A) : _mist),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: forCard ? const Color(0xFFFFE3AE) : const Color(0xFFE3F1EC),
              shape: BoxShape.circle,
            ),
            child: Icon(item.icon, size: 21, color: forCard ? const Color(0xFF8A5A00) : brandGreen),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 2),
                Text(item.title,
                    style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: forCard ? const Color(0xFF5C3D00) : _ink,
                        height: 1.3)),
                const SizedBox(height: 4),
                Text(item.body,
                    style: TextStyle(
                        fontSize: 13.5, color: forCard ? const Color(0xFF5C3D00) : _muted, height: 1.45)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
