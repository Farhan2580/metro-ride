import 'package:material_ui/material_ui.dart';

// Reading the card: see scan_sheet.dart (showScanSheet).

/// A white rounded card with padding, used on every screen.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) {
    return Card(margin: EdgeInsets.zero, child: Padding(padding: padding, child: child));
  }
}

/// Big bold page title.
class PageTitle extends StatelessWidget {
  final String text;
  const PageTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(text,
        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Color(0xFF14211D), letterSpacing: -0.3));
  }
}

/// How long the balance lasts, in days with trips (see AppStore.ridingDaysLeft).
String formatDaysLeft(double? days) {
  if (days == null) return 'Scan after a few trips to see how long your balance lasts';
  if (days < 1) return 'Not enough for a full day of riding';
  final d = days.floor();
  return 'Enough for about $d more ${d == 1 ? 'day' : 'days'} of riding';
}
