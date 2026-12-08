import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'domain.dart';
import 'planner.dart';

class SecureSession extends LocalStorage {
  const SecureSession(this.vault, this.key);
  final FlutterSecureStorage vault;
  final String key;

  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;
  @override
  Future<String?> accessToken() => vault.read(key: key);
  @override
  Future<void> removePersistedSession() => vault.delete(key: key);
  @override
  Future<void> persistSession(String persistSessionString) =>
      vault.write(key: key, value: persistSessionString);
}

class SupabaseRemote implements PlannerRemote {
  const SupabaseRemote(this.client, this.account);
  final SupabaseClient client;
  final String account;

  @override
  bool get ready => client.auth.currentSession?.user.id == account;

  @override
  Future<Json> apply(Operation operation) async => jsonMap(
    await client.rpc('orbita_apply', params: {'operation': operation.toJson()}),
  );

  @override
  Future<Json> pull(int cursor) async => jsonMap(
    await client.rpc('orbita_pull', params: {'after_cursor': cursor}),
  );

  @override
  Future<void> upload(String path, Uint8List bytes, String mime) async {
    await client.storage
        .from('orbita-images')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: mime, upsert: true),
        );
  }

  @override
  Future<Uint8List> image(String path) =>
      client.storage.from('orbita-images').download(path);
}
