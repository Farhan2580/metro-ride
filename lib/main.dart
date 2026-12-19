import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'data/stations.dart';
import 'screens/card_screen.dart';
import 'screens/home_screen.dart';
import 'screens/journey_screen.dart';
import 'screens/live_screen.dart';
import 'screens/notices_screen.dart';
import 'screens/ride_screen.dart';
import 'services/alert_book.dart';
import 'services/app_store.dart';
import 'services/card_launch.dart';
import 'services/ride.dart';
import 'services/sounds.dart';
import 'services/service_push.dart';
import 'theme.dart';
import 'widgets/ride_cab.dart';
import 'widgets/scan_sheet.dart';

export 'theme.dart' show brandAmber, brandGreen;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Credits shown on the app's licences page: the bundled font, and the map data.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Plus Jakarta Sans'], await rootBundle.loadString('assets/fonts/OFL.txt'));
    yield const LicenseEntryWithLineBreaks(
      ['OpenStreetMap'],
      'The Line 6 track and station positions, and the streets and buildings on the Live map, '
          'come from OpenStreetMap: © OpenStreetMap contributors. The data is available under the '
          'Open Database License (ODbL) 1.0, https://opendatacommons.org/licenses/odbl/1-0/. '
          'Map tiles: OpenFreeMap (openfreemap.org), with OpenMapTiles.',
    );
  });
  await AppStore.instance.load();
  await AlertBook.instance.load();
  await Sounds.instance.load();
  runApp(const MetroSathiApp());
}

class MetroSathiApp extends StatelessWidget {
  const MetroSathiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Dhaka Metro Ride',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const MainShell(),
    );
  }
}

/// The bottom navigation bar and the five main tabs.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  /// Lets any screen switch tabs, e.g. the Home "Plan trip" button.
  static void goToTab(BuildContext context, int index) {
    context.findAncestorStateOfType<_MainShellState>()?.select(index);
  }

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  void select(int i) => setState(() => _index = i);

  @override
  void initState() {
    super.initState();
    // A card held to the phone opens the app (or reaches it while open): read it.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      CardLaunch.listen(_readCardNow);
      if (await CardLaunch.launchedByCard()) _readCardNow();
      // Metro service alerts: tapping one opens Notices.
      await ServicePush.start(openNotices: _openNotices);
      await ServicePush.askOnce();
    });
  }

  void _openNotices() {
    if (mounted) NoticesScreen.open(context);
  }

  void _readCardNow() {
    if (!mounted || AppStore.instance.busy || !cardTapStartsRead) return;
    select(0);
    showScanSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    // Each feature has its own tab; Notices opens from the bell on Home.
    // Ride's cockpit is the 3D view from the cab.
    const screens = [
      HomeScreen(),
      CardScreen(),
      LiveScreen(),
      RideScreen(cockpit: rideCab),
      JourneyScreen(),
    ];
    // Every tab stays alive (keeps its scroll), and switching fades the new
    // tab in with a small rise. Hidden tabs don't paint or animate.
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            for (var i = 0; i < screens.length; i++)
              IgnorePointer(
                ignoring: i != _index,
                child: ExcludeSemantics(
                  excluding: i != _index,
                  // The fade must sit outside TickerMode, or the tab being
                  // left can't animate out and stays on screen.
                  child: AnimatedOpacity(
                    key: ValueKey('tab-$i'),
                    opacity: i == _index ? 1 : 0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                    child: AnimatedSlide(
                      offset: i == _index ? Offset.zero : const Offset(0, 0.012),
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      child: TickerMode(enabled: i == _index, child: screens[i]),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // A ride keeps using GPS on other tabs; say so, and lead back to it.
          ListenableBuilder(
            listenable: RideController.instance,
            builder: (context, _) => AnimatedSize(
              duration: const Duration(milliseconds: 220),
              child: RideController.instance.running && _index != _rideTab
                  ? _RideRunningBar(onTap: () => select(_rideTab))
                  : const SizedBox(width: double.infinity),
            ),
          ),
          NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: select,
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
              NavigationDestination(
                  icon: Icon(Icons.credit_card_outlined), selectedIcon: Icon(Icons.credit_card), label: 'Card'),
              NavigationDestination(icon: Icon(Icons.train_outlined), selectedIcon: Icon(Icons.train), label: 'Live'),
              NavigationDestination(icon: Icon(Icons.speed_outlined), selectedIcon: Icon(Icons.speed), label: 'Ride'),
              NavigationDestination(
                  icon: Icon(Icons.route_outlined), selectedIcon: Icon(Icons.route), label: 'Journey'),
            ],
          ),
        ],
      ),
    );
  }
}

const _rideTab = 3;

/// A thin bar above the tabs while a ride runs: where you are going next.
class _RideRunningBar extends StatelessWidget {
  final VoidCallback onTap;
  const _RideRunningBar({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ride = RideController.instance;
    final next = ride.next;
    final dist = ride.distanceToNext;
    final detail = next == null
        ? (ride.simulating ? 'Simulated ride' : 'Finding you on Line 6')
        : 'Next: ${openStations[next].name}${dist == null ? '' : ', ${(dist / 1000).toStringAsFixed(1)} km'}';
    return Material(
      color: const Color(0xFF13295C),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(color: Color(0xFF3BE3A8), shape: BoxShape.circle),
              ),
              const SizedBox(width: 10),
              const Text('Ride running',
                  style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFFBFD2F5), fontSize: 13)),
              ),
              const Icon(Icons.chevron_right, color: Colors.white70, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
