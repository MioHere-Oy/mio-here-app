import 'package:flutter/material.dart';
import 'animal_shapes.dart';

const islandCream = Color(0xfff8f8f0);
const islandInk = Color(0xff794f27);
const islandMint = Color(0xffe6f9f6);
const islandTeal = Color(0xff19c8b9);
const islandContent = Color(0xfff7f3df);
const islandBody = Color(0xff725d42);
// Animal Island's app-yellow palette gives actions a visible face on parchment.
const islandAction = Color(0xfff7cd67);
const islandDisabled = Color(0xfff0ece2);

ThemeData islandTheme() {
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: 'Nunito',
    fontFamilyFallback: const ['NotoSansSC'],
    scaffoldBackgroundColor: islandCream,
    colorScheme: ColorScheme.fromSeed(
      seedColor: islandTeal,
      primary: islandInk,
      onPrimary: islandCream,
      primaryContainer: islandMint,
      onPrimaryContainer: islandInk,
      surface: islandCream,
      onSurface: islandInk,
      outline: const Color(0xffc4b89e),
    ),
  );
  final rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(24),
  );
  final text = base.textTheme.apply(
    bodyColor: islandBody,
    displayColor: islandInk,
  );
  return base.copyWith(
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: islandCream,
      modalBackgroundColor: islandCream,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    textTheme: text.copyWith(
      bodyLarge: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
      bodyMedium: text.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
      bodySmall: text.bodySmall?.copyWith(fontWeight: FontWeight.w500),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.hovered) ? islandTeal : islandInk,
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(
            fontFamily: 'Nunito',
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: const BorderSide(color: Color(0xffc4b89e), width: 2),
      checkColor: const WidgetStatePropertyAll(islandCream),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: islandCream,
      foregroundColor: islandInk,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: islandContent,
      elevation: 0,
      shape: rounded.copyWith(side: const BorderSide(color: Color(0xffc4b89e))),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      iconColor: islandInk,
      titleTextStyle: TextStyle(
        fontFamily: 'Nunito',
        fontWeight: FontWeight.w800,
        fontSize: 16,
        color: islandInk,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: 'Nunito',
        fontSize: 13,
        color: islandBody,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(48, 54)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(
            fontFamily: 'Nunito',
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? islandDisabled
              : islandAction,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? const Color(0xff8a7b66)
              : islandInk,
        ),
        shape: WidgetStateProperty.resolveWith(
          (states) => AnimalButtonBorder(
            depth: states.contains(WidgetState.pressed)
                ? 1
                : states.contains(WidgetState.disabled)
                ? 0
                : 5,
          ),
        ),
        elevation: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.pressed) ||
                  states.contains(WidgetState.disabled)
              ? 0
              : 0,
        ),
        shadowColor: const WidgetStatePropertyAll(Color(0xff1d5142)),
        animationDuration: const Duration(milliseconds: 250),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 50),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        shape: const StadiumBorder(),
        side: const BorderSide(color: Color(0xffc4b89e), width: 2),
        textStyle: const TextStyle(
          fontFamily: 'Nunito',
          fontWeight: FontWeight.w800,
          fontSize: 14,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: islandContent,
      contentPadding: const EdgeInsets.all(18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(50),
        borderSide: const BorderSide(color: Color(0xffc4b89e), width: 2),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(50),
        borderSide: const BorderSide(color: Color(0xffc4b89e), width: 2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(50),
        borderSide: const BorderSide(color: Color(0xffffcc00), width: 2),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: islandContent,
      indicatorColor: islandMint,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: 'Nunito',
          fontSize: 11,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w900
              : FontWeight.w700,
          color: islandInk,
        ),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: islandContent,
      shape: AnimalModalBorder(),
    ),
    popupMenuTheme: PopupMenuThemeData(color: islandContent, shape: rounded),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: islandBody,
    ),
  );
}
