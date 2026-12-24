import 'package:drift/drift.dart';

import 'db_connection_native.dart'
    if (dart.library.html) 'db_connection_web.dart' as impl;

/// Opens a platform-appropriate Drift [QueryExecutor].
///
/// Uses SQLite via `NativeDatabase` on Android, iOS, and desktop, and
/// `WebDatabase` (sql.js) on web builds.
QueryExecutor openDatabaseConnection() => impl.openDatabaseConnection();
