import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbita/cloud.dart';
import 'package:orbita/domain.dart';
import 'package:orbita/local_store_native.dart';
import 'package:orbita/planner.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show SupabaseClient, AuthClientOptions, AuthFlowType;
import 'package:timezone/data/latest.dart' as tz;

const endpoint = String.fromEnvironment('ORBITA_TEST_URL');
const publishableKey = String.fromEnvironment('ORBITA_TEST_KEY');

Future<void> drain(Planner planner) async {
  if (!planner.syncing) await planner.sync();
  for (var attempt = 0; planner.syncing && attempt < 400; attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  expect(planner.syncing, isFalse);
}

class AdjustableRemote implements PlannerRemote {
  AdjustableRemote(this.service);
  final PlannerRemote service;
  bool online = true;
  bool loseResponse = false;
  @override
  bool get ready => online && service.ready;

  @override
  Future<Json> apply(Operation operation) async {
    final reply = await service.apply(operation);
    if (loseResponse) {
      loseResponse = false;
      throw StateError('Resposta perdida depois do commit');
    }
    return reply;
  }

  @override
  Future<Json> pull(int cursor) => service.pull(cursor);
  @override
  Future<Uint8List> image(String path) => service.image(path);
  @override
  Future<void> upload(String path, Uint8List bytes, String mime) =>
      service.upload(path, bytes, mime);
}

void main() {
  setUpAll(() {
    tz.initializeTimeZones();
    useDesktopSqlite();
  });

  test(
    'SQLite isola snapshots por conta e preserva fila após reabertura',
    () async {
      final db = sqlite3.openInMemory();
      addTearDown(db.dispose);
      final store = SqliteStore(db);
      final userA = await Planner.open(account: 'A', store: store);
      await userA.save('journal', 'dia', {'text': 'privado'});
      userA.dispose();
      final userB = await Planner.open(account: 'B', store: store);
      expect(userB.kind('journal'), isEmpty);
      userB.dispose();
      final reopened = await Planner.open(account: 'A', store: store);
      expect(reopened.kind('journal').single.data['text'], 'privado');
      reopened.dispose();

      final op = Operation(uuid.v4(), [
        Change(uuid.v4(), 'task', {'title': 'Pendente'}),
      ]);
      await store.write('pending', {
        'queue': [op.toJson()],
        'cursor': 8,
      });
      final pending = Snapshot(await store.read('pending'));
      expect(pending.queue.single.id, op.id);
      expect(pending.cursor, 8);
      expect(Snapshot(await store.read('B')).queue, isEmpty);
    },
  );

  test(
    'dois clientes Supabase convergem, recuperam perda de resposta e isolam contas',
    () async {
      final deviceA = SupabaseClient(
        endpoint,
        publishableKey,
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
          autoRefreshToken: false,
        ),
      );
      final deviceB = SupabaseClient(
        endpoint,
        publishableKey,
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
          autoRefreshToken: false,
        ),
      );
      final another = SupabaseClient(
        endpoint,
        publishableKey,
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
          autoRefreshToken: false,
        ),
      );
      final nonce = DateTime.now().microsecondsSinceEpoch;
      final email = 'orbita-$nonce@example.com';
      const password = 'Orbita-local-test-7%';
      final auth = await deviceA.auth.signUp(email: email, password: password);
      expect(auth.session, isNotNull);
      final user = auth.user!.id;
      await deviceB.auth.signInWithPassword(email: email, password: password);
      final otherUser = await another.auth.signUp(
        email: 'other-$nonce@example.com',
        password: password,
      );
      final otherService = SupabaseRemote(another, otherUser.user!.id);
      final serviceA = AdjustableRemote(SupabaseRemote(deviceA, user));
      final serviceB = AdjustableRemote(SupabaseRemote(deviceB, user));
      final dbA = sqlite3.openInMemory();
      final dbB = sqlite3.openInMemory();
      final storeA = SqliteStore(dbA);
      final storeB = SqliteStore(dbB);
      var a = await Planner.open(
        account: user,
        store: storeA,
        remote: serviceA,
      );
      final b = await Planner.open(
        account: user,
        store: storeB,
        remote: serviceB,
      );
      addTearDown(() async {
        a.dispose();
        b.dispose();
        dbA.dispose();
        dbB.dispose();
        await deviceA.dispose();
        await deviceB.dispose();
        await another.dispose();
      });
      final task = uuid.v4();
      final check = uuid.v4();
      await a.save('task', task, {'title': 'Caminhada'});
      await drain(a);
      await drain(b);
      expect(b.byId(task)?.title, 'Caminhada');

      await b.save('task', task, {'title': 'Caminhada no parque'});
      await drain(b);
      await drain(a);
      expect(a.byId(task)?.title, 'Caminhada no parque');

      serviceA.online = false;
      await a.save('check', check, {
        'title': 'Caminhada',
        'taskId': task,
        'target': 30,
        'actual': 15,
        'date': '2026-12-07',
      });
      expect(a.pending, isTrue);
      expect(a.xp, 5);
      a.dispose();
      a = await Planner.open(account: user, store: storeA, remote: serviceA);
      expect(a.byId(check)?.xp, 5);
      expect(a.pending, isTrue);
      serviceA.online = true;
      serviceA.loseResponse = true;
      await drain(a);
      expect(a.syncFailed, isTrue);
      expect(a.pending, isTrue);
      await drain(a);
      await drain(b);
      expect(a.pending, isFalse);
      expect(b.kind('check').single.xp, 5);
      expect(b.confirmedXp, 5);

      serviceB.online = false;
      await b.save('check', check, {'actual': 30});
      await a.save('check', check, {'actual': 21});
      await drain(a);
      serviceB.online = true;
      await drain(b);
      expect(b.conflicts.single['fields'], ['actual']);
      await b.resolve({check: true});
      await drain(b);
      await drain(a);
      expect(a.byId(check)?.xp, 10);
      expect(b.byId(check)?.xp, 10);

      serviceB.online = false;
      await b.save('task', task, {'title': 'Edição offline'});
      await a.delete(a.byId(task)!);
      await drain(a);
      serviceB.online = true;
      await drain(b);
      expect(b.conflicts.single['deleted'], isTrue);
      await b.resolve({task: true});
      await drain(b);
      expect(b.byId(task), isNull);
      expect(
        b.kind('recovered').single.data['original']['title'],
        'Edição offline',
      );
      expect((await otherService.pull(0))['records'], isEmpty);

      final reinstalled = await Planner.open(
        account: user,
        store: SqliteStore(sqlite3.openInMemory()),
        remote: serviceA,
      );
      await drain(reinstalled);
      expect(reinstalled.byId(check)?.xp, 10);
      reinstalled.dispose();
    },
    skip: endpoint.isEmpty || publishableKey.isEmpty,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
