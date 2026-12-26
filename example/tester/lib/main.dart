import 'dart:io';

import 'package:flutter/material.dart';
import 'package:sqlite3/sqlite3.dart';

import 'screens/terminal_screen.dart';
import 'theme/app_theme.dart';

/// Keep the Windows lock until the tester exits so a second instance cannot
/// reconcile an active payment.
late final RandomAccessFile instanceLock;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  Widget home;
  try {
    final root = Platform.environment['LOCALAPPDATA']!;
    final dir = Directory(root + r'\YarSoft\AcquiringTester')
      ..createSync(recursive: true);
    instanceLock = File(dir.path + r'\tester.lock')
        .openSync(mode: FileMode.append);
    instanceLock.lockSync(FileLock.exclusive);
    final db = sqlite3.open(dir.path + r'\journal.sqlite');
    db.execute(
      'PRAGMA busy_timeout=3000; PRAGMA synchronous=FULL; CREATE TABLE IF NOT EXISTS settings(id INTEGER PRIMARY KEY,profile TEXT NOT NULL)',
    );
    home = TerminalScreen(db: db);
  } catch (_) {
    home = const Scaffold(
      body: Center(
        child: Text(
          'Перевірте, чи вже відкритий тестер і чи доступний журнал. Операції заблоковано.',
        ),
      ),
    );
  }
  runApp(
    MaterialApp(
      title: 'YarSoft Acquiring Tester',
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: home,
    ),
  );
}
