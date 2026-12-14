// Home: the drawn card, reading it, a few notes and the quick actions.

import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../services/alert_book.dart';
import '../services/app_store.dart';
import '../widgets/common.dart';
import '../widgets/metro_card.dart';
import '../widgets/motion.dart';
import '../widgets/scan_sheet.dart';
import '../widgets/service_status.dart';
import 'notices_screen.dart';
import 'recharge_screen.dart';

const _ink = Color(0xFF14211D);
const _muted = Color(0xFF4A5752);
const _mist = Color(0xFFD5DDD8);
const _mint = Color(0xFFE3F1EC);

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    final book = AlertBook.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([store, book]),
      builder: (context, _) {
        final card = store.latest;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Dhaka Metro Ride',
                          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: _ink, letterSpacing: -0.3)),
                      // Says up front that this isn't the metro's own app.
                      Text('Unofficial rider app', style: TextStyle(fontSize: 13.5, color: _muted)),
                    ],
                  ),
                ),
                _NoticesBell(alert: store.shouldWarnLowBalance || store.pendingRecharge > 0 || book.unseen()),
              ],
            ),
            const SizedBox(height: 12),
            const ServiceStatusCard(),
            Reveal(
              once: 'home-card',
              order: 0,
              child: MetroCard(card: card, backFacts: card == null ? null : cardBackFacts(card)),
            ),
            const SizedBox(height: 16),
            Reveal(
              once: 'home-buttons',
              order: 1,
              child: _ReadButtons(
                read: FilledButton.icon(
                  onPressed: store.busy ? null : () => showScanSheet(context),
                  icon: const Icon(Icons.contactless),
                  label: Text(card == null ? 'Tap card to read' : 'Read card again'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                ),
                demo: card == null || card.isDemo
                    ? OutlinedButton(
                        onPressed: store.useDemoCard,
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                        child: const Text('Try demo card'),
                      )
                    : null,
              ),
            ),
            if (card != null) ...[
              const SizedBox(height: 10),
              Text(formatDaysLeft(store.ridingDaysLeft()),
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: _muted)),
            ],
            const SizedBox(height: 20),
            if (store.shouldWarnLowBalance)
              _Note(
                icon: Icons.warning_amber_rounded,
                title: 'Balance running low',
                body: 'Recharge online now so you skip the queue.',
                action: 'Recharge',
                onTap: () => _openRecharge(context),
              ),
            if (store.pendingRecharge > 0)
              _Note(
                icon: Icons.schedule,
                title: 'Recharge pending: Tk ${store.pendingRecharge}',
                body: 'Tap your card on an AVM at any station to load it.',
                action: 'How it works',
                onTap: () => _openRecharge(context),
              ),
            // Everything else has its own tab; Home keeps the card and recharging.
            Reveal(
              once: 'home-recharge',
              order: 2,
              child: _RechargeRow(onTap: () => _openRecharge(context)),
            ),
            const SizedBox(height: 24),
            const Text(
              'Dhaka Metro Ride is not an official DTCA or DMTCL app. It only reads your card; it never changes it.',
              style: TextStyle(fontSize: 12, color: _muted, height: 1.4),
              textAlign: TextAlign.center,
            ),
          ],
        );
      },
    );
  }

  void _openRecharge(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RechargeScreen()));
  }
}

/// Read the card, and (before a real card) try the demo one: side by side,
/// or one under the other when large text won't fit them in a row.
class _ReadButtons extends StatelessWidget {
  final Widget read;
  final Widget? demo;
  const _ReadButtons({required this.read, this.demo});

  @override
  Widget build(BuildContext context) {
    final demo = this.demo;
    if (demo == null) return read;
    if (MediaQuery.textScalerOf(context).scale(10) > 11.5) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [read, const SizedBox(height: 10), demo],
      );
    }
    return Row(children: [Expanded(child: read), const SizedBox(width: 10), demo]);
  }
}

/// The bell at the top of Home; a dot shows when there's something about
/// your card or a metro alert not yet seen. Opens Notices as its own page.
class _NoticesBell extends StatelessWidget {
  final bool alert;
  const _NoticesBell({required this.alert});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Notices',
      onPressed: () => NoticesScreen.open(context),
      icon: Badge(
        isLabelVisible: alert,
        backgroundColor: brandAmber,
        smallSize: 9,
        child: const Icon(Icons.notifications_outlined, color: _ink, size: 26),
      ),
    );
  }
}

class _RechargeRow extends StatelessWidget {
  final VoidCallback onTap;
  const _RechargeRow({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: _mist)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: const BoxDecoration(color: _mint, shape: BoxShape.circle),
                  child: const Icon(Icons.add_card, color: brandGreen, size: 22),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Recharge your card',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
                      SizedBox(height: 2),
                      Text('Pay online, then tap your card at an AVM',
                          style: TextStyle(fontSize: 13, color: _muted)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: _muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final String action;
  final VoidCallback onTap;
  const _Note({required this.icon, required this.title, required this.body, required this.action, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF6E5),
        border: Border.all(color: const Color(0xFFF1D49A)),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: const Color(0xFF8A5A00)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF5C3D00))),
                const SizedBox(height: 4),
                Text(body, style: const TextStyle(fontSize: 13, color: Color(0xFF5C3D00), height: 1.35)),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: onTap,
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: const Color(0xFF8A5A00)),
                    child: Text(action),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
