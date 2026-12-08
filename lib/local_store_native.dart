import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as android;
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

import 'domain.dart';
import 'local_store.dart';

const _schema = '''
  CREATE TABLE IF NOT EXISTS account_snapshot (
    account TEXT PRIMARY KEY, contents TEXT NOT NULL
  )
''';
const _readSql = 'SELECT contents FROM account_snapshot WHERE account = ?';
const _writeSql = '''
  INSERT OR REPLACE INTO account_snapshot (account, contents) VALUES (?, ?)
''';

Future<LocalStore> openStore() async {
  final directory = await getApplicationSupportDirectory();
  await Directory(directory.path).create(recursive: true);
  final path = p.join(directory.path, 'orbita.sqlite3');
  if (Platform.isAndroid) {
    final database = await android.openDatabase(
      path,
      version: 1,
      onConfigure: (db) async {
        await db.rawQuery('PRAGMA journal_mode = WAL');
        await db.execute('PRAGMA synchronous = FULL');
      },
      onCreate: (db, _) => db.execute(_schema),
    );
    return AndroidStore(database);
  }
  useDesktopSqlite();
  return SqliteStore(sqlite3.open(path));
}

void useDesktopSqlite() {
  if (Platform.isLinux) {
    open.overrideFor(
      OperatingSystem.linux,
      () => DynamicLibrary.open('libsqlite3.so.0'),
    );
  }
  if (Platform.isWindows) {
    open.overrideFor(
      OperatingSystem.windows,
      () => DynamicLibrary.open('winsqlite3.dll'),
    );
  }
}

class AndroidStore implements LocalStore {
  AndroidStore(this.database);
  final android.Database database;

  @override
  Future<Json> read(String account) async {
    final rows = await database.rawQuery(_readSql, [account]);
    return _decode(rows);
  }

  @override
  Future<void> write(String account, Json contents) =>
      database.execute(_writeSql, [account, jsonEncode(contents)]);
}

class SqliteStore implements LocalStore {
  SqliteStore(this.database) {
    database.execute('PRAGMA journal_mode = WAL');
    database.execute('PRAGMA synchronous = FULL');
    database.execute('PRAGMA busy_timeout = 5000');
    database.execute(_schema);
    database.execute('PRAGMA user_version = 1');
  }

  final Database database;

  @override
  Future<Json> read(String account) async =>
      _decode(database.select(_readSql, [account]));

  @override
  Future<void> write(String account, Json contents) async {
    // One statement commits the confirmed records, queue and cursor together.
    database.execute(_writeSql, [account, jsonEncode(contents)]);
  }
}

Json _decode(List<Map<String, Object?>> rows) =>
    rows.isEmpty ? {} : jsonMap(jsonDecode(rows.single['contents'] as String));
