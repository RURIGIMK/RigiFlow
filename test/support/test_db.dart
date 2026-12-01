import 'package:rigiflow/core/database/app_database.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Gives each test a fresh in-memory database through the real schema
/// and migrations.
Future<void> useFreshDatabase() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  await AppDatabase().close();
  AppDatabase.overridePath = inMemoryDatabasePath;
}
