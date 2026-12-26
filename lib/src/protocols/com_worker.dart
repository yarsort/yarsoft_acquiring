import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Only fixed scripts go on the command line. A private Windows pipe carries
/// commands to the child, while stdout carries JSON replies.
final class ComWorker {
  final Process process;
  final StreamIterator<String> lines;
  int _handle = INVALID_HANDLE_VALUE;
  ComWorker._(this.process)
    : lines = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );

  static Future<ComWorker> start(String script) async {
    if (!Platform.isWindows) throw UnsupportedError('Windows only');
    final shell =
        Platform.environment['SystemRoot']! +
        r'\SysWOW64\WindowsPowerShell\v1.0\powershell.exe';
    final random = Random.secure();
    final name =
        'yarsoft-${base64Url.encode(List.generate(24, (_) => random.nextInt(256)))}';
    final process = await Process.start(
      shell,
      [
        '-NoLogo',
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-Command',
        _init + script,
      ],
      environment: {'YARSOFT_CHANNEL': name},
    );
    unawaited(process.stderr.drain<void>());
    await process.stdin.close();
    final worker = ComWorker._(process);
    try {
      if (!await worker.lines.moveNext().timeout(const Duration(seconds: 10)) ||
          worker.lines.current != 'ready') {
        throw const OSError('COM worker startup failed');
      }
      worker._handle = using(
        (arena) => CreateFile(
          (r'\\.\pipe\' + name).toNativeUtf16(allocator: arena),
          GENERIC_WRITE,
          0,
          nullptr,
          OPEN_EXISTING,
          0,
          0,
        ),
      );
      if (worker._handle == INVALID_HANDLE_VALUE) {
        throw const OSError('Cannot connect to COM worker');
      }
      return worker;
    } catch (_) {
      await worker.close();
      rethrow;
    }
  }

  void send(String command) {
    if (_handle == INVALID_HANDLE_VALUE) throw StateError('Closed COM worker');
    final bytes = utf8.encode('$command\n');
    if (bytes.length > 4096) throw ArgumentError('Oversize command');
    using((arena) {
      final data = arena<Uint8>(bytes.length);
      data.asTypedList(bytes.length).setAll(0, bytes);
      final count = arena<Uint32>();
      if (WriteFile(_handle, data, bytes.length, count, nullptr) == 0 ||
          count.value != bytes.length) {
        throw const OSError('COM worker disconnected');
      }
    });
  }

  void endInput() {
    if (_handle != INVALID_HANDLE_VALUE) {
      CloseHandle(_handle);
      _handle = INVALID_HANDLE_VALUE;
    }
  }

  Future<void> close() async {
    endInput();
    await process.exitCode.timeout(
      const Duration(seconds: 2),
      onTimeout: () {
        process.kill();
        return -1;
      },
    );
    await lines.cancel();
  }
}

const _init = r'''
$ErrorActionPreference='Stop'
$user=[Security.Principal.WindowsIdentity]::GetCurrent().User
$acl=[IO.Pipes.PipeSecurity]::new()
$acl.SetAccessRuleProtection($true,$false)
$acl.AddAccessRule([IO.Pipes.PipeAccessRule]::new($user,'FullControl','Allow'))
$pipe=[IO.Pipes.NamedPipeServerStream]::new($env:YARSOFT_CHANNEL,'In',1,'Byte','Asynchronous',8192,8192,$acl)
$pending=$pipe.BeginWaitForConnection($null,$null)
[Console]::WriteLine('ready')
if (!$pending.AsyncWaitHandle.WaitOne(10000)) {throw 'No client'}
$pipe.EndWaitForConnection($pending)
$reader=[IO.StreamReader]::new($pipe,[Text.UTF8Encoding]::new($false))
''';
