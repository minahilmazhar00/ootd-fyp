import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// OOTD design tokens, taken from the Figma style guide ("ootd. Soft style, everyday confidence.")
/// and measured from the 390 x 844 screen frames.
abstract final class AppColors {
  // Brand palette (style guide swatches)
  static const lilac = Color(0xFFE8DDFB);
  static const mint = Color(0xFFDFF2E8);
  static const white = Color(0xFFFFFFFF);
  static const sky = Color(0xFFDCEAFB);
  static const cocoa = Color(0xFF634F4B); // primary: buttons, script headings, selected chips
  static const peach = Color(0xFFF9EFE6); // used on chips and mood cards

  // Surfaces
  static const background = Color(0xFFFBF9FF);
  static const surface = white;
  static const imageWell = Color(0xFFF5F2F7); // grey-lilac frame around outfit images
  static const imageTile = Color(0xFFECEBE6); // warm grey behind product photos

  // Text
  static const ink = Color(0xFF382E38); // titles
  static const muted = Color(0xFF826E80); // subtitles, eyebrows, meta, nav labels
  static const hint = Color(0xFFA899A6);

  // Feedback
  static const error = Color(0xFFB4544F);
  static const errorSoft = Color(0xFFFBE7E5);
  static const success = Color(0xFF3F7A5C);

  /// Soft accents in the order the designs cycle through them.
  static const accents = [lilac, mint, sky, peach];
}

abstract final class AppRadii {
  static const sm = 12.0;
  static const md = 16.0; // fields, product image tiles
  static const lg = 20.0; // item cards, image wells
  static const xl = 24.0; // hero cards, mood cards
  static const pill = 999.0;
}

abstract final class AppSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0; // screen side padding
  static const xxl = 32.0;
  static const screen = EdgeInsets.symmetric(horizontal: xl);
}

/// Caveat for expressive script headings, Nunito for the rounded interface.
abstract final class AppText {
  static TextStyle script(double size, {Color color = AppColors.cocoa}) =>
      GoogleFonts.caveat(fontSize: size, color: color, height: 1.15, fontWeight: FontWeight.w500);

  static TextStyle _nunito(double size, FontWeight weight, Color color, {double height = 1.35, double? spacing}) =>
      GoogleFonts.nunito(fontSize: size, fontWeight: weight, color: color, height: height, letterSpacing: spacing);

  static final display = script(40); // "Hello, lovely!"
  static final eyebrow = _nunito(13, FontWeight.w600, AppColors.muted, spacing: 0.4);
  static final headline = _nunito(28, FontWeight.w800, AppColors.ink, height: 1.2); // "Good to see you!"
  static final title = _nunito(21, FontWeight.w700, AppColors.ink, height: 1.25); // section titles
  static final cardTitle = _nunito(16, FontWeight.w700, AppColors.ink);
  static final body = _nunito(16, FontWeight.w400, AppColors.muted, height: 1.45);
  static final bodyInk = _nunito(16, FontWeight.w400, AppColors.ink, height: 1.45);
  static final label = _nunito(14, FontWeight.w600, AppColors.cocoa);
  static final meta = _nunito(13, FontWeight.w500, AppColors.muted);
  static final button = _nunito(17, FontWeight.w700, AppColors.white);
  static final chip = _nunito(15, FontWeight.w500, AppColors.ink);
  static final nav = _nunito(14, FontWeight.w500, AppColors.muted);
}

abstract final class AppMotion {
  static const fast = Duration(milliseconds: 160);
  static const medium = Duration(milliseconds: 260);
  static const curve = Curves.easeOutCubic;
}
