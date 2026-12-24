import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:sqlite3/open.dart';

/// Global Flutter test bootstrap.
///
/// On Windows, `drift`'s `NativeDatabase.memory()` requires `sqlite3.dll` to be
/// discoverable via `DynamicLibrary.open`. Rather than requiring developers to
/// manually add Python's `DLLs` folder to `PATH`, this hook automatically
/// locates `sqlite3.dll` from common Windows installation directories.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  if (Platform.isWindows) {
    open.overrideFor(OperatingSystem.windows, _openWindowsSqlite3);
  }
  await testMain();
}

DynamicLibrary _openWindowsSqlite3() {
  // 1. Try default system/PATH resolution first.
  try {
    return DynamicLibrary.open('sqlite3.dll');
  } on ArgumentError {
    // Fall through to well-known Windows locations.
  }

  for (final candidatePath in _windowsSqlite3Candidates()) {
    if (File(candidatePath).existsSync()) {
      try {
        return DynamicLibrary.open(candidatePath);
      } on ArgumentError {
        // Try next candidate (e.g., 32-bit vs 64-bit mismatch).
      }
    }
  }

  // Re-run default lookup to surface the standard Dart FFI error message.
  return DynamicLibrary.open('sqlite3.dll');
}

Iterable<String> _windowsSqlite3Candidates() sync* {
  final env = Platform.environment;

  // Explicit environment override if provided.
  final explicitPath = env['SQLITE3_DLL'] ?? env['SQLITE3_LIB_PATH'];
  if (explicitPath != null && explicitPath.isNotEmpty) {
    yield explicitPath;
  }

  // Python installations under %LOCALAPPDATA%\Programs\Python\Python3*\DLLs\sqlite3.dll
  final localAppData = env['LOCALAPPDATA'];
  if (localAppData != null && localAppData.isNotEmpty) {
    yield* _pythonDllsIn(Directory('$localAppData\\Programs\\Python'));
  }

  // System-wide Python installations under C:\Python* and %ProgramFiles%\Python*
  yield* _pythonDllsIn(Directory(r'C:\'));
  final programFiles = env['ProgramFiles'];
  if (programFiles != null && programFiles.isNotEmpty) {
    yield* _pythonDllsIn(Directory(programFiles));
  }

  // Conda / Scoop / MSYS2 common locations.
  final userProfile = env['USERPROFILE'];
  if (userProfile != null && userProfile.isNotEmpty) {
    yield '$userProfile\\miniconda3\\Library\\bin\\sqlite3.dll';
    yield '$userProfile\\anaconda3\\Library\\bin\\sqlite3.dll';
    yield '$userProfile\\scoop\\apps\\sqlite\\current\\sqlite3.dll';
  }
  yield r'C:\ProgramData\miniconda3\Library\bin\sqlite3.dll';
  yield r'C:\ProgramData\anaconda3\Library\bin\sqlite3.dll';
  yield r'C:\msys64\ucrt64\bin\sqlite3.dll';
  yield r'C:\msys64\mingw64\bin\sqlite3.dll';

  // Sibling DLLs directory of any Python directory already on PATH.
  final pathVar = env['PATH'] ?? env['Path'] ?? '';
  for (final rawEntry in pathVar.split(';')) {
    final entry = rawEntry.trim();
    if (entry.isEmpty) continue;
    yield '$entry\\sqlite3.dll';
    yield '$entry\\DLLs\\sqlite3.dll';
  }
}

Iterable<String> _pythonDllsIn(Directory parentDir) sync* {
  if (!parentDir.existsSync()) return;
  try {
    final pythonDirs = parentDir
        .listSync(followLinks: false)
        .whereType<Directory>()
        .where((dir) {
          final name = dir.path.split(Platform.pathSeparator).last;
          return name.toLowerCase().startsWith('python3');
        })
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));

    for (final dir in pythonDirs) {
      yield '${dir.path}\\DLLs\\sqlite3.dll';
    }
  } on FileSystemException {
    // Ignore directories we cannot list.
  }
}
