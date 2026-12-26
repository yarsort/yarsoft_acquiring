import 'package:flutter/material.dart';

const blue = Color(0xff087fbe);
const ink = Color(0xff17283b);
const subtle = Color(0xff53687d);
const line = Color(0xffdce5ef);
const paper = Color(0xfff4f7fb);
const danger = Color(0xffb6412c);
const corners = BorderRadius.all(Radius.circular(12));
const panelStyle = BoxDecoration(
  color: Colors.white,
  borderRadius: corners,
  border: Border.fromBorderSide(BorderSide(color: line)),
);

ThemeData appTheme() {
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
  const border = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(8)),
    borderSide: BorderSide(color: line),
  );
  return ThemeData(
    useMaterial3: false,
    scaffoldBackgroundColor: paper,
    fontFamily: 'Segoe UI',
    colorScheme: const ColorScheme.light().copyWith(
      primary: blue,
      onSurface: ink,
      surface: Colors.white,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      enabledBorder: border,
      border: border,
      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 15),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        elevation: 0,
        backgroundColor: blue,
        foregroundColor: Colors.white,
        shadowColor: Colors.transparent,
        shape: shape,
        minimumSize: const Size(0, 42),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        minimumSize: const Size(0, 42),
        padding: const EdgeInsets.symmetric(horizontal: 13),
        backgroundColor: const Color(0xffeff8ff),
        side: const BorderSide(color: Color(0xffc4e1f5)),
      ),
    ),
  );
}
