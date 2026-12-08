import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'domain.dart';
import 'local_store.dart';

Future<LocalStore> openStore() async => BrowserStore();

class BrowserStore implements LocalStore {
  final _preferences = SharedPreferencesAsync();

  @override
  Future<Json> read(String account) async {
    final raw = await _preferences.getString('orbita.snapshot.$account');
    return raw == null ? {} : jsonMap(jsonDecode(raw));
  }

  @override
  Future<void> write(String account, Json contents) =>
      _preferences.setString('orbita.snapshot.$account', jsonEncode(contents));
}
