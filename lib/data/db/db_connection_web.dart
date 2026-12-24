import 'package:drift/drift.dart';
import 'package:drift/web.dart';

/// Opens a browser-backed SQLite database using sql.js on web platforms.
QueryExecutor openDatabaseConnection() {
  return WebDatabase('chess_analyzer_db');
}
