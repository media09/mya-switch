import 'package:flutter/material.dart';

const Color primaryColor = Colors.orange;
const Color secondaryColor = Colors.white;
const Color tertiaryColor = Color(0xFF000000);
const Color fourthColor = Colors.orange;
const Color fithColor = Colors.white;
const Color fithColor70 = Colors.white70;
const Color fithColor54 = Colors.white54;


final ThemeData appTheme = ThemeData(

    appBarTheme: const AppBarTheme(
    iconTheme: IconThemeData(
      color: Colors.white,
    ),
  ),

  fontFamily: 'Poppins',
    textTheme: TextTheme(
    bodyLarge: TextStyle(fontSize: 14),
    bodyMedium: TextStyle(fontSize: 12),
    titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
  ),
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF075C3B),
    primary: primaryColor,
    secondary: secondaryColor,
    tertiary: tertiaryColor,
    primaryContainer: fithColor,
    primaryFixedDim: fithColor70,
    onPrimaryFixedVariant: fithColor70,

  ),
  useMaterial3: true,
  inputDecorationTheme: const InputDecorationTheme(
    border: OutlineInputBorder(),
    focusedBorder: OutlineInputBorder(
      borderSide: BorderSide(color: Color(0xFF075C3B), width: 2),
    ),
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      backgroundColor: Color(0xFFFFA500),
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
    ),
  ),
);
