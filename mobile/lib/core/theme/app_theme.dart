import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Material theme tuned to the OOTD design so default widgets (dialogs, sheets, snackbars,
/// text selection) match the Figma look instead of stock Material styling.
ThemeData buildAppTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.cocoa,
      primary: AppColors.cocoa,
      onPrimary: AppColors.white,
      secondary: AppColors.lilac,
      onSecondary: AppColors.cocoa,
      surface: AppColors.background,
      onSurface: AppColors.ink,
      error: AppColors.error,
    ),
    scaffoldBackgroundColor: AppColors.background,
    splashFactory: InkSparkle.splashFactory,
  );
  return base.copyWith(
    textTheme: GoogleFonts.nunitoTextTheme(base.textTheme).apply(
      bodyColor: AppColors.ink,
      displayColor: AppColors.ink,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.xl)),
      titleTextStyle: AppText.title,
      contentTextStyle: AppText.body,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.background,
      showDragHandle: true,
      dragHandleColor: AppColors.lilac,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.xl)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.cocoa,
      contentTextStyle: AppText.body.copyWith(color: AppColors.white, fontSize: 15),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: AppColors.cocoa,
      selectionColor: AppColors.lilac,
      selectionHandleColor: AppColors.cocoa,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.cocoa),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppColors.white : AppColors.muted),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppColors.cocoa : AppColors.lilac),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
  );
}
