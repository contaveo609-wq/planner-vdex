import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import 'domain.dart';
import 'local_store.dart';

abstract interface class PlannerRemote {
  bool get ready;
  Future<Json> apply(Operation operation);
  Future<Json> pull(int cursor);
  Future<void> upload(String path, Uint8List bytes, String mime);
  Future<Uint8List> image(String path);
}

class Snapshot {
  Snapshot([Json contents = const {}])
    : cursor = number(contents, 'cursor'),
      confirmed = {
        for (final row in jsonRows(contents['records']).map(Record.fromJson))
          row.id: row,
      },
      queue = jsonRows(contents['queue']).map(Operation.fromJson).toList(),
      conflicts = jsonRows(contents['conflicts']),
      media = jsonMap(contents['media']);

  int cursor;
  final Map<String, Record> confirmed;
  final List<Operation> queue;
  List<Json> conflicts;
  final Json media;

  Json toJson() => {
    'cursor': cursor,
    'records': confirmed.values.map((row) => row.toJson()).toList(),
    'queue': queue.map((op) => op.toJson()).toList(),
    'conflicts': conflicts,
    'media': media,
  };

  Map<String, Record> view() {
    final result = Map<String, Record>.from(confirmed);
    for (final operation in queue) {
      for (final change in operation.changes) {
        if (change.kind == 'prestige') continue;
        final current =
            result[change.id] ?? Record(id: change.id, kind: change.kind);
        if (current.deleted && conflicts.isNotEmpty) continue;
        result[change.id] = current.withChange(
          change.patch,
          change.remove,
          currentCycle(result.values),
        );
      }
    }
    return result;
  }

  void accept(Record row) {
    if ((confirmed[row.id]?.rev ?? 0) <= row.rev) confirmed[row.id] = row;
  }
}

class Planner extends ChangeNotifier {
  Planner._(this.account, this._store, this.remote, this._data) {
    _view = _data.view();
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(sync()),
    );
  }

  static Future<Planner> open({
    required String account,
    required LocalStore store,
    PlannerRemote? remote,
    bool seed = false,
  }) async {
    final state = Snapshot(await store.read(account));
    if (seed && state.confirmed.isEmpty) {
      for (final row in demoRecords()) {
        state.confirmed[row.id] = row;
      }
      await store.write(account, state.toJson());
    }
    return Planner._(account, store, remote, state);
  }

  final String account;
  final LocalStore _store;
  final PlannerRemote? remote;
  Snapshot _data;
  late Map<String, Record> _view;
  late final Timer _timer;
  Future<void> _serial = Future.value();
  bool _disposed = false;
  bool syncing = false;
  bool contacted = false;
  bool syncFailed = false;

  bool get offlineDemo => remote == null;
  bool get pending => _data.queue.isNotEmpty;
  List<Json> get conflicts => List.unmodifiable(_data.conflicts);
  String get syncLabel {
    if (conflicts.isNotEmpty) return 'Conflito para resolver';
    if (pending || syncing || syncFailed) return 'Aguardando sincronização';
    return contacted ? 'Sincronizado' : 'Salvo neste dispositivo';
  }

  Iterable<Record> get records => _view.values.where((row) => !row.deleted);
  Iterable<Record> kind(String kind) =>
      records.where((row) => row.kind == kind);
  Record? byId(String id) {
    final row = _view[id];
    return row == null || row.deleted ? null : row;
  }

  static final prefsId = idFor('preferences');
  Json get preferences => byId(prefsId)?.data ?? {};
  DateTime get today =>
      accountToday(string(preferences, 'zone', 'America/Sao_Paulo'));
  int get cycle => currentCycle(records);
  int get xp => records
      .where((row) => row.cycle == cycle)
      .fold(0, (sum, row) => sum + row.xp);
  int get confirmedXp {
    final confirmedCycle = currentCycle(_data.confirmed.values);
    return _data.confirmed.values
        .where((row) => !row.deleted && row.cycle == confirmedCycle)
        .fold(0, (sum, row) => sum + row.xp);
  }

  Future<void> _save(void Function(Snapshot) update) {
    final next = _serial.then((_) async {
      if (_disposed) return;
      final state = Snapshot(_data.toJson());
      update(state);
      await _store.write(account, state.toJson());
      _data = state;
      _view = state.view();
      _notify();
    });
    _serial = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> save(String kind, String id, Json fields, {Record? base}) =>
      submit([Change(id, kind, fields, base: base)]);
  Future<void> delete(Record row) =>
      submit([Change(row.id, row.kind, {}, remove: true, base: row)]);

  Future<void> submit(List<Change> changes) async {
    await _save((state) {
      final view = state.view();
      final edits = <Change>[];
      for (final change in changes) {
        final prior = change.base ?? view[change.id];
        final fields = <String, dynamic>{
          for (final field in change.patch.entries)
            if (!(prior?.data.containsKey(field.key) ?? false) ||
                !const DeepCollectionEquality().equals(
                  prior?.data[field.key],
                  field.value,
                ))
              field.key: field.value,
        };
        if (fields.isEmpty && !change.remove) continue;
        edits.add(
          Change(
            change.id,
            change.kind,
            fields,
            remove: change.remove,
            base: prior,
          ),
        );
        final row = view[change.id] ?? Record(id: change.id, kind: change.kind);
        view[change.id] = row.withChange(
          fields,
          change.remove,
          currentCycle(view.values),
        );
      }
      if (edits.isEmpty) return;
      for (final (key, title, count, target) in milestones(view.values)) {
        final id = idFor('achievement/$key');
        if (count >= target && !view.containsKey(id)) {
          final fields = {'title': title};
          edits.add(Change(id, 'achievement', fields));
          view[id] = Record(id: id, kind: 'achievement', data: fields);
        }
      }
      if (offlineDemo) {
        for (final change in edits) {
          state.confirmed[change.id] = view[change.id]!;
        }
      } else {
        state.queue.add(Operation(uuid.v4(), edits));
      }
    });
    unawaited(sync());
  }

  Future<void> sync() async {
    final service = remote;
    if (_disposed || syncing || service == null || !service.ready) return;
    syncing = true;
    syncFailed = false;
    _notify();
    try {
      await _pull(service);
      while (!_disposed && _data.queue.isNotEmpty && _data.conflicts.isEmpty) {
        final operation = _data.queue.first;
        final prepared = await _prepareMedia(service, operation);
        final result = await service
            .apply(prepared)
            .timeout(const Duration(seconds: 15));
        if (_disposed) return;
        await _save((state) {
          for (final value in jsonRows(result['records'])) {
            state.accept(Record.fromJson(value));
          }
          if (string(result, 'status') == 'conflict') {
            state.conflicts = jsonRows(result['conflicts']);
          } else if (string(result, 'status') == 'applied') {
            for (final change in operation.changes) {
              final path = string(change.patch, 'imagePath');
              final payload = string(change.patch, 'imageUpload');
              if (payload.isNotEmpty) state.media[path] = payload;
            }
            state.queue.removeAt(0);
          } else {
            throw StateError('Resposta inesperada');
          }
        });
      }
      await _pull(service);
      contacted = true;
    } catch (_) {
      syncFailed = true;
    } finally {
      syncing = false;
      _notify();
    }
  }

  Future<Operation> _prepareMedia(
    PlannerRemote service,
    Operation operation,
  ) async {
    final changes = <Change>[];
    for (final change in operation.changes) {
      final payload = string(change.patch, 'imageUpload');
      if (payload.isEmpty) {
        changes.add(change);
        continue;
      }
      final path = string(change.patch, 'imagePath');
      await service
          .upload(
            path,
            base64Decode(payload),
            string(change.patch, 'imageMime'),
          )
          .timeout(const Duration(seconds: 20));
      final patch = {...change.patch}..remove('imageUpload');
      changes.add(
        Change(
          change.id,
          change.kind,
          patch,
          remove: change.remove,
          base: change.base,
        ),
      );
    }
    return Operation(operation.id, changes);
  }

  Future<void> _pull(PlannerRemote service, {bool reset = false}) async {
    if (reset) {
      // Apply a fresh copy only when all pages arrived. Local operations stay queued.
      final confirmed = <String, Record>{};
      var cursor = 0;
      while (!_disposed) {
        final page = await service
            .pull(cursor)
            .timeout(const Duration(seconds: 15));
        for (final value in jsonRows(page['records'])) {
          final row = Record.fromJson(value);
          confirmed[row.id] = row;
        }
        cursor = number(page, 'cursor', cursor);
        if (!flag(page, 'more')) break;
      }
      await _save((state) {
        state.confirmed
          ..clear()
          ..addAll(confirmed);
        state.cursor = cursor;
      });
      return;
    }
    while (!_disposed) {
      final cursor = _data.cursor;
      final page = await service
          .pull(cursor)
          .timeout(const Duration(seconds: 15));
      final rows = jsonRows(page['records']);
      if (rows.isEmpty) return;
      await _save((state) {
        for (final value in rows) {
          state.accept(Record.fromJson(value));
        }
        state.cursor = number(page, 'cursor', cursor);
      });
      if (!flag(page, 'more')) return;
    }
  }

  Future<void> reload() async {
    final service = remote;
    if (service == null || !service.ready || syncing) return;
    syncing = true;
    _notify();
    try {
      await _pull(service, reset: true);
    } finally {
      syncing = false;
      _notify();
    }
    await sync();
  }

  Future<void> resolve(Map<String, bool> keepMine) async {
    await _save((state) {
      if (state.conflicts.isEmpty || state.queue.isEmpty) return;
      final blocked = state.queue.removeAt(0);
      final next = <Change>[];
      for (final change in blocked.changes) {
        final conflict = state.conflicts
            .where((item) => item['id'] == change.id)
            .firstOrNull;
        final current = state.confirmed[change.id];
        final patch = {...change.patch};
        if (conflict != null && keepMine[change.id] != true) {
          for (final field in (conflict['fields'] as List? ?? [])) {
            patch.remove(field);
          }
          if (current?.deleted == true ||
              change.remove ||
              flag(conflict, 'whole')) {
            continue;
          }
        }
        if (conflict != null && current?.deleted == true && !change.remove) {
          final data = {
            ...?change.base?.data,
            ...patch,
            'recoveredFrom': change.id,
          };
          next.add(
            Change(uuid.v4(), 'recovered', {
              'kind': change.kind,
              'original': data,
            }),
          );
        } else if (patch.isNotEmpty || change.remove) {
          next.add(
            Change(
              change.id,
              change.kind,
              patch,
              remove: change.remove,
              base: current,
            ),
          );
        }
      }
      if (next.isNotEmpty) state.queue.insert(0, Operation(uuid.v4(), next));
      state.conflicts = [];
    });
    unawaited(sync());
  }

  Future<Uint8List?> profileImage(Record profile) async {
    final path = string(profile.data, 'imagePath');
    final payload = string(
      profile.data,
      'imageUpload',
      string(_data.media, path),
    );
    if (payload.isNotEmpty) return base64Decode(payload);
    if (path.isEmpty || remote?.ready != true) return null;
    try {
      final bytes = await remote!
          .image(path)
          .timeout(const Duration(seconds: 10));
      await _save((state) => state.media[path] = base64Encode(bytes));
      return bytes;
    } catch (_) {
      return null;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer.cancel();
    super.dispose();
  }
}

Iterable<Record> demoRecords() sync* {
  final day = dateKey(accountToday('America/Sao_Paulo'));
  final today = civilParse(day);
  yield Record(id: Planner.prefsId, kind: 'preferences', data: {'pause': true});
  final items = [
    ('Ler 20 páginas', 'amount', 20, 20),
    ('Beber água', 'amount', 8, 5),
    ('Caminhar ao ar livre', 'duration', 1800, 0),
    ('Planejar o dia seguinte', 'check', 1, 0),
  ];
  for (final (title, mode, target, actual) in items) {
    final id = idFor('demo/$title');
    yield Record(
      id: id,
      kind: 'task',
      data: {
        'title': title,
        'schedules': [
          {
            'from': day,
            'anchor': day,
            'frequency': 'daily',
            'mode': mode,
            'target': target,
          },
        ],
      },
    );
    if (actual > 0) {
      final row = {
        'title': title,
        'taskId': id,
        'date': day,
        'target': target,
        'actual': actual,
      };
      yield Record(
        id: idFor('check/$id/$day'),
        kind: 'check',
        data: row,
        xp: xpFor('check', row),
        cycle: 1,
      );
    }
  }
  yield Record(
    id: idFor('demo/focus'),
    kind: 'routine',
    data: {
      'title': 'Bloco de foco',
      'category': 'Trabalho',
      'weekday': today.weekday,
      'start': '09:00',
      'end': '10:30',
    },
  );
  yield Record(
    id: idFor('demo/move'),
    kind: 'routine',
    data: {
      'title': 'Tempo ao ar livre',
      'category': 'Bem-estar',
      'weekday': today.weekday,
      'start': '17:00',
      'end': '17:45',
    },
  );
  yield Record(
    id: idFor('demo/goal'),
    kind: 'goal',
    data: {
      'title': 'Montar um canto de leitura',
      'description': 'Um lugar tranquilo para ler todo dia.',
      'start': day,
      'due': dateKey(plusDays(today, 12)),
      'period': 'once',
      'difficulty': 2,
      'steps': [
        {'id': idFor('demo/step1'), 'title': 'Escolher o espaço'},
        {'id': idFor('demo/step2'), 'title': 'Organizar os livros'},
      ],
    },
  );
}
