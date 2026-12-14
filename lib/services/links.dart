import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Official links. Check them once in a while in case they change.
class Links {
  static const rapidPass = 'https://rapidpass.com.bd/';
  static const pathao = 'https://pathao.com/';
  static const uber = 'https://m.uber.com/';

  static String mapsSearch(String query) =>
      'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(query)}';
}

/// Opens a web link in the browser or the matching app.
Future<void> openLink(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Could not open $url')),
    );
  }
}
