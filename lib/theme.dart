// The app's colours, font and motion defaults.

import 'package:material_ui/material_ui.dart';

const Color brandGreen = Color(0xFF0F5C4D);
const Color brandAmber = Color(0xFFE8A33D);

ThemeData buildTheme() {
  return ThemeData(
    useMaterial3: true,
    // Plus Jakarta Sans, bundled in assets/fonts (SIL Open Font License).
    fontFamily: 'Jakarta',
    colorScheme: ColorScheme.fromSeed(seedColor: brandGreen, primary: brandGreen),
    scaffoldBackgroundColor: const Color(0xFFF4F6F3),
    // Android's current page motion: the new page fades and slides in while
    // the old one moves back.
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
    }),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: const Color(0xFFD7EEE6),
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontFamily: 'Jakarta',
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? brandGreen : const Color(0xFF4A5752),
          )),
    ),
    cardTheme: const CardThemeData(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        side: BorderSide(color: Color(0xFFDDE3DF)),
      ),
    ),
  );
}
