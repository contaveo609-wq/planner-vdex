import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

typedef Json = Map<String, dynamic>;
const uuid = Uuid();
const scorePolicy = 1;

Json jsonMap(Object? value) => Map<String, dynamic>.from(value as Map? ?? {});
List<Json> jsonRows(Object? value) =>
    (value as List? ?? []).map(jsonMap).toList();
String string(Json row, String key, [String fallback = '']) =>
    row[key] is String ? row[key] as String : fallback;
int number(Json row, String key, [int fallback = 0]) =>
    row[key] is num ? (row[key] as num).toInt() : fallback;
bool flag(Json row, String key) => row[key] == true;
String idFor(String key) =>
    uuid.v5(Namespace.url.value, 'https://orbita.app/id/$key');

DateTime civil(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);
DateTime civilParse(String value) => civil(DateTime.parse(value));
String dateKey(DateTime value) => DateFormat('yyyy-MM-dd').format(value);
String shortDate(DateTime value) => DateFormat('dd/MM', 'pt_BR').format(value);
String longDate(DateTime value) =>
    DateFormat("EEEE, d 'de' MMMM", 'pt_BR').format(value);
String monthLabel(DateTime value) =>
    DateFormat("MMMM 'de' yyyy", 'pt_BR').format(value);
String currency(int cents) =>
    NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(cents / 100);
DateTime plusDays(DateTime day, int days) => day.add(Duration(days: days));
DateTime weekStart(DateTime day) => plusDays(day, 1 - day.weekday);
DateTime accountToday(String zone, [DateTime? now]) =>
    civil(tz.TZDateTime.from(now ?? DateTime.now(), tz.getLocation(zone)));

class Record {
  const Record({
    required this.id,
    required this.kind,
    this.data = const {},
    this.rev = 0,
    this.deleted = false,
    this.xp = 0,
    this.cycle = 0,
  });

  factory Record.fromJson(Json row) => Record(
    id: string(row, 'id'),
    kind: string(row, 'kind'),
    data: jsonMap(row['data']),
    rev: number(row, 'rev'),
    deleted: flag(row, 'deleted'),
    xp: number(row, 'xp'),
    cycle: number(row, 'cycle'),
  );

  final String id;
  final String kind;
  final Json data;
  final int rev;
  final bool deleted;
  final int xp;
  final int cycle;
  String get title => string(data, 'title');

  Json toJson() => {
    'id': id,
    'kind': kind,
    'data': data,
    'rev': rev,
    'deleted': deleted,
    'xp': xp,
    'cycle': cycle,
  };

  Record withChange(Json patch, bool remove, int activeCycle) {
    final next = {...data, ...patch};
    final value = remove ? 0 : xpFor(kind, next);
    return Record(
      id: id,
      kind: kind,
      data: next,
      rev: rev,
      deleted: remove,
      xp: value,
      cycle: cycle == 0 && value > 0 ? activeCycle : cycle,
    );
  }
}

class Change {
  const Change(
    this.id,
    this.kind,
    this.patch, {
    this.remove = false,
    this.base,
  });
  factory Change.fromJson(Json row) => Change(
    string(row, 'id'),
    string(row, 'kind'),
    jsonMap(row['patch']),
    remove: flag(row, 'remove'),
    base: row['base'] == null ? null : Record.fromJson(jsonMap(row['base'])),
  );

  final String id;
  final String kind;
  final Json patch;
  final bool remove;
  final Record? base;

  Change against(Record? record) =>
      Change(id, kind, patch, remove: remove, base: record);
  Json toJson() => {
    'id': id,
    'kind': kind,
    'patch': patch,
    'remove': remove,
    'base': base?.toJson(),
  };
}

class Operation {
  const Operation(this.id, this.changes);
  factory Operation.fromJson(Json row) => Operation(
    string(row, 'id'),
    jsonRows(row['changes']).map(Change.fromJson).toList(),
  );

  final String id;
  final List<Change> changes;
  Json toJson() => {
    'id': id,
    'changes': changes.map((change) => change.toJson()).toList(),
  };
}

int xpFor(String kind, Json data) => switch (kind) {
  'check' =>
    10 *
        number(data, 'actual').clamp(0, math.max(1, number(data, 'target'))) ~/
        math.max(1, number(data, 'target')),
  'goalRun' when flag(data, 'done') =>
    number(data, 'difficulty', 1).clamp(1, 3) * 20,
  'journal' when string(data, 'text').trim().isNotEmpty => 5,
  'training'
      when jsonRows(data['sets']).isNotEmpty || number(data, 'cardio') > 0 =>
    10,
  'challenge' => 30,
  _ => 0,
};

int currentCycle(Iterable<Record> records) => records.fold(
  1,
  (cycle, row) => !row.deleted && row.kind == 'prestige'
      ? math.max(cycle, number(row.data, 'cycle') + 1)
      : cycle,
);
int levelFor(int xp) => math.min(30, xp ~/ 100 + 1);

Json scheduleOn(Record record, DateTime day) {
  final key = dateKey(day);
  Json current = {};
  for (final version in jsonRows(record.data['schedules'])) {
    if (string(version, 'from').compareTo(key) <= 0) current = version;
  }
  return current;
}

bool checklistDue(Json schedule, DateTime day) {
  final startKey = string(schedule, 'anchor');
  if (startKey.isEmpty ||
      dateKey(day).compareTo(startKey) < 0 ||
      flag(schedule, 'paused')) {
    return false;
  }
  final start = civilParse(startKey);
  return switch (string(schedule, 'frequency')) {
    'once' => day == start,
    'daily' => true,
    'days' => (schedule['weekdays'] as List? ?? []).contains(day.weekday),
    'interval' =>
      day.difference(start).inDays % math.max(1, number(schedule, 'every')) ==
          0,
    _ => false,
  };
}

DateTime? nextChecklistDate(Record task, DateTime day) {
  for (var offset = 0; offset <= 366; offset++) {
    final candidate = plusDays(day, offset);
    if (checklistDue(scheduleOn(task, candidate), candidate)) return candidate;
  }
  return null;
}

int timerSeconds(Json data, [DateTime? now]) {
  final started = DateTime.tryParse(string(data, 'timerStarted'));
  final elapsed = started == null
      ? 0
      : math.max(0, (now ?? DateTime.now()).difference(started).inSeconds);
  return number(data, 'timerSeconds') + elapsed;
}

DateTime cycleStart(DateTime day, String period) => switch (period) {
  'weekly' => weekStart(day),
  'monthly' => DateTime.utc(day.year, day.month),
  'yearly' => DateTime.utc(day.year),
  _ => day,
};

DateTime cycleEnd(DateTime day, String period) => switch (period) {
  'weekly' => plusDays(weekStart(day), 6),
  'monthly' => DateTime.utc(day.year, day.month + 1, 0),
  'yearly' => DateTime.utc(day.year, 12, 31),
  _ => day,
};

bool financeDue(Json schedule, DateTime day) {
  final key = string(schedule, 'anchor');
  if (key.isEmpty || flag(schedule, 'paused')) return false;
  final start = civilParse(key);
  if (day.isBefore(start)) return false;
  final lastDay = DateTime.utc(day.year, day.month + 1, 0).day;
  return switch (string(schedule, 'frequency')) {
    'weekly' => day.weekday == start.weekday,
    'monthly' => day.day == math.min(start.day, lastDay),
    'yearly' =>
      day.month == start.month && day.day == math.min(start.day, lastDay),
    _ => day == start,
  };
}

int? parseCents(String value) {
  final normalized = value.trim().replaceAll(RegExp(r'\s'), '');
  if (!RegExp(r'^(?:\d{1,3}(?:\.\d{3})+|\d+)(?:,\d{1,2})?$')
      .hasMatch(normalized)) {
    return null;
  }
  final parts = normalized.replaceAll('.', '').split(',');
  final whole = int.tryParse(parts.first);
  if (whole == null || whole > 999999999) return null;
  final fraction = parts.length == 1
      ? 0
      : int.parse(parts.last.padRight(2, '0'));
  return whole * 100 + fraction;
}

List<Json> replaceSchedule(Record? row, Json version) {
  final effectiveDate = string(version, 'from');
  return [
    ...jsonRows(row?.data['schedules'])
        .where((item) => string(item, 'from').compareTo(effectiveDate) < 0),
    version,
  ];
}

const weekdayLabels = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
const frequencies = {
  'once': 'Uma vez',
  'daily': 'Todos os dias',
  'days': 'Dias fixos',
  'quota': 'Vezes por semana',
  'interval': 'A cada N dias',
};
const periods = {
  'once': 'Uma vez',
  'weekly': 'Semanal',
  'monthly': 'Mensal',
  'yearly': 'Anual',
};
const moods = ['Ótimo', 'Bem', 'Neutro', 'Difícil', 'Péssimo'];

List<(String, String, int, int)> milestones(Iterable<Record> records) {
  final active = records.where((row) => !row.deleted);
  final checks = active
      .where(
        (row) =>
            row.kind == 'check' &&
            number(row.data, 'actual') >= number(row.data, 'target', 1),
      )
      .length;
  final goals = active
      .where((row) => row.kind == 'goalRun' && flag(row.data, 'done'))
      .length;
  final journal = active.where((row) => row.kind == 'journal').length;
  final challenges = active.where((row) => row.kind == 'challenge').length;
  return [
    ('first-check', 'Primeira tarefa', checks, 1),
    ('ten-checks', 'Ritmo de 10 tarefas', checks, 10),
    ('first-goal', 'Primeira meta', goals, 1),
    ('seven-journals', 'Sete entradas no diário', journal, 7),
    ('first-challenge', 'Primeiro desafio', challenges, 1),
  ];
}
