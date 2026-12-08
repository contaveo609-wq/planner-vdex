import 'domain.dart';
import 'local_store_native.dart'
    if (dart.library.js_interop) 'local_store_web.dart'
    as platform;

abstract interface class LocalStore {
  Future<Json> read(String account);
  Future<void> write(String account, Json contents);
}

Future<LocalStore> openLocalStore() => platform.openStore();
