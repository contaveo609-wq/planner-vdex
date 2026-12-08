import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'domain.dart';
import 'planner.dart';
import 'widgets.dart';

class WorkoutPage extends StatelessWidget {
  const WorkoutPage(this.planner, {super.key});
  final Planner planner;
  @override
  Widget build(BuildContext context) {
    final plans = planner.kind('workout').toList();
    final history = planner.kind('training').toList()
      ..sort(
        (a, b) =>
            string(b.data, 'instant').compareTo(string(a.data, 'instant')),
      );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          'Treinos',
          action: addButton('Nova ficha', () => editWorkout(context, planner)),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Section(
                'Fichas',
                action: TextButton(
                  onPressed: () => logWorkout(context, planner),
                  child: const Text('Registrar cardio'),
                ),
              ),
              if (plans.isEmpty) const Empty('Monte sua ficha de exercícios.'),
              for (final plan in plans)
                RecordTile(
                  plan.title,
                  leading: const Icon(Icons.fitness_center),
                  subtitle:
                      '${jsonRows(plan.data['exercises']).length} exercícios',
                  onTap: () => logWorkout(context, planner, plan: plan),
                  trailing: IconButton(
                    tooltip: 'Editar ficha',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => editWorkout(context, planner, row: plan),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('Histórico e cargas'),
              if (history.isEmpty)
                const Empty('Registre uma sessão para ver a evolução.'),
              for (final entry in history)
                RecordTile(
                  entry.title,
                  subtitle:
                      '${shortDate(civilParse(string(entry.data, 'date')))} · ${entry.xp} XP',
                  onTap: () => workoutDetails(context, entry, history),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<void> editWorkout(
  BuildContext context,
  Planner planner, {
  Record? row,
}) async {
  final initial = jsonRows(row?.data['exercises']);
  await Editor.open<void>(
    context,
    row == null ? 'Nova ficha' : 'Editar ficha',
    (editor) {
      final exercises = editor.value('exercises', initial);
      return [
        editor.input(
          'title',
          'Nome da ficha',
          initial: row?.title ?? '',
          required: true,
        ),
        for (var i = 0; i < exercises.length; i++)
          Row(
            children: [
              Expanded(
                child: Text(
                  '${i + 1}. ${string(exercises[i], 'title')} · ${number(exercises[i], 'series')} séries',
                ),
              ),
              IconButton(
                tooltip: 'Editar exercício',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final updated = await exerciseDialog(
                    editor.context,
                    exercises[i],
                  );
                  if (updated != null && editor.mounted) {
                    editor.put('exercises', [...exercises]..[i] = updated);
                  }
                },
              ),
              IconButton(
                tooltip: 'Subir exercício',
                icon: const Icon(Icons.arrow_upward),
                onPressed: i == 0
                    ? null
                    : () {
                        final copy = [...exercises];
                        copy.insert(i - 1, copy.removeAt(i));
                        editor.put('exercises', copy);
                      },
              ),
              IconButton(
                tooltip: 'Remover exercício',
                icon: const Icon(Icons.close),
                onPressed: () =>
                    editor.put('exercises', [...exercises]..removeAt(i)),
              ),
            ],
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Adicionar exercício'),
          onPressed: () async {
            final item = await exerciseDialog(editor.context, {});
            if (item != null && editor.mounted) {
              editor.put('exercises', [...exercises, item]);
            }
          },
        ),
      ];
    },
    (editor) async {
      final exercises = editor.value('exercises', initial);
      if (exercises.isEmpty) {
        throw const FormatException('Adicione um exercício.');
      }
      await planner.save('workout', row?.id ?? uuid.v4(), {
        'title': editor.text('title'),
        'exercises': exercises,
      });
      if (editor.mounted) editor.close();
    },
  );
}

Future<Json?> exerciseDialog(BuildContext context, Json initial) =>
    Editor.open<Json>(
      context,
      'Exercício',
      (editor) => [
        editor.input(
          'title',
          'Nome',
          initial: string(initial, 'title'),
          required: true,
        ),
        editor.integerField(
          'series',
          'Séries',
          number(initial, 'series', 3),
          min: 1,
          max: 12,
        ),
        editor.integerField(
          'reps',
          'Repetições previstas',
          number(initial, 'reps', 10),
          min: 1,
          max: 500,
        ),
        editor.input(
          'load',
          'Carga prevista em kg',
          initial: string(initial, 'load', '0'),
          required: true,
          type: const TextInputType.numberWithOptions(decimal: true),
          validate: validateLoad,
        ),
        editor.integerField(
          'rest',
          'Descanso em segundos',
          number(initial, 'rest', 60),
          max: 3600,
        ),
        editor.input(
          'rir',
          'RIR previsto (opcional)',
          initial: string(initial, 'rir'),
          type: TextInputType.number,
          validate: validateRir,
        ),
      ],
      (editor) async => editor.close({
        'id': string(initial, 'id', uuid.v4()),
        'title': editor.text('title'),
        'series': editor.integer('series'),
        'reps': editor.integer('reps'),
        'load': editor.text('load'),
        'rest': editor.integer('rest'),
        'rir': editor.text('rir'),
      }),
    );

String? validateLoad(String text) {
  final value = double.tryParse(text.replaceAll(',', '.'));
  return value == null || !value.isFinite || value < 0 || value > 10000
      ? 'Digite uma carga válida.'
      : null;
}

String? validateRir(String text) {
  final value = int.tryParse(text);
  return text.isEmpty || value != null && value >= 0 && value <= 30
      ? null
      : 'Use um valor de 0 a 30.';
}

Future<void> logWorkout(
  BuildContext context,
  Planner planner, {
  Record? plan,
}) async {
  final exercises = jsonRows(plan?.data['exercises']);
  final history =
      planner
          .kind('training')
          .where((row) => string(row.data, 'workoutId') == plan?.id)
          .toList()
        ..sort(
          (a, b) =>
              string(b.data, 'instant').compareTo(string(a.data, 'instant')),
        );
  final previous = jsonRows(history.firstOrNull?.data['sets']);
  await Editor.open<void>(
    context,
    plan?.title ?? 'Registrar cardio',
    (editor) => [
      editor.date('day', 'Data', planner.today),
      for (final exercise in exercises) ...[
        const Divider(),
        Text(
          '${string(exercise, 'title')} · descanso ${number(exercise, 'rest')} s',
          style: Theme.of(editor.context).textTheme.titleMedium,
        ),
        for (var i = 0; i < number(exercise, 'series'); i++) ...[
          const SizedBox(height: 9),
          Text('Série ${i + 1}'),
          ...setFields(editor, exercise, i, previous),
        ],
      ],
      const SizedBox(height: 10),
      editor.input('cardioType', 'Modalidade de cardio'),
      editor.integerField('cardio', 'Minutos de cardio', 0, max: 600),
    ],
    (editor) async {
      final sets = <Json>[];
      for (final exercise in exercises) {
        final id = string(exercise, 'id');
        for (var i = 0; i < number(exercise, 'series'); i++) {
          final reps = editor.integer('reps/$id/$i');
          if (reps == 0) continue;
          sets.add({
            'exerciseId': id,
            'title': string(exercise, 'title'),
            'index': i,
            'reps': reps,
            'load': editor.text('load/$id/$i'),
            'rir': editor.text('rir/$id/$i'),
          });
        }
      }
      final cardio = editor.integer('cardio');
      if (sets.isEmpty && cardio == 0) {
        throw const FormatException('Registre uma série ou minutos de cardio.');
      }
      await planner.save('training', uuid.v4(), {
        'title':
            plan?.title ??
            (editor.text('cardioType').isEmpty
                ? 'Cardio'
                : editor.text('cardioType')),
        if (plan != null) 'workoutId': plan.id,
        'date': dateKey(editor.value('day', planner.today)),
        'instant': DateTime.now().toUtc().toIso8601String(),
        'sets': sets,
        'cardio': cardio,
        'cardioType': editor.text('cardioType'),
      });
      if (editor.mounted) editor.close();
    },
  );
}

List<Widget> setFields(
  EditorState editor,
  Json exercise,
  int index,
  List<Json> previous,
) {
  final id = string(exercise, 'id');
  final prev = previous
      .where((row) => row['exerciseId'] == id && row['index'] == index)
      .firstOrNull;
  return [
    if (prev != null)
      Text(
        'Última sessão · ${number(prev, 'reps')} repetições × ${string(prev, 'load')} kg',
      ),
    Row(
      children: [
        Expanded(
          child: editor.integerField(
            'reps/$id/$index',
            'Repetições',
            number(prev ?? exercise, 'reps'),
            max: 500,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: editor.input(
            'load/$id/$index',
            'Carga em kg',
            initial: string(prev ?? exercise, 'load', '0'),
            required: true,
            type: const TextInputType.numberWithOptions(decimal: true),
            validate: validateLoad,
          ),
        ),
      ],
    ),
    editor.input(
      'rir/$id/$index',
      'RIR (opcional)',
      initial: string(prev ?? exercise, 'rir'),
      type: TextInputType.number,
      validate: validateRir,
    ),
  ];
}

Future<void> workoutDetails(
  BuildContext context,
  Record entry,
  List<Record> history,
) => showDialog<void>(
  context: context,
  builder: (context) {
    final sets = jsonRows(entry.data['sets']);
    return AlertDialog(
      title: Text(entry.title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final set in sets)
                Text(
                  '${string(set, 'title')} · ${number(set, 'reps')} × ${string(set, 'load')} kg',
                ),
              if (number(entry.data, 'cardio') > 0)
                Text(
                  '${string(entry.data, 'cardioType', 'Cardio')} · ${number(entry.data, 'cardio')} min',
                ),
              for (final id
                  in sets.map((set) => string(set, 'exerciseId')).toSet()) ...[
                const Divider(),
                Text(
                  'Cargas anteriores · ${string(sets.firstWhere((set) => set['exerciseId'] == id), 'title')}',
                ),
                for (final previous
                    in history.where((row) => row.id != entry.id).take(20))
                  if (jsonRows(previous.data['sets'])
                          .where((set) => set['exerciseId'] == id)
                          .toList()
                      case final loads when loads.isNotEmpty)
                    Text(
                      '${shortDate(civilParse(string(previous.data, 'date')))} · ${loads.map((set) => '${string(set, 'load')} kg').join(', ')}',
                    ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fechar'),
        ),
      ],
    );
  },
);

class ChallengePage extends StatelessWidget {
  const ChallengePage(this.planner, {super.key});
  final Planner planner;
  @override
  Widget build(BuildContext context) {
    final templates = planner.kind('challengeTemplate').toList();
    final runs = planner.kind('challenge').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          'Desafios',
          action: addButton(
            'Novo modelo',
            () => editChallenge(context, planner),
          ),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('Modelos'),
              if (templates.isEmpty)
                const Empty('Crie um modelo com tarefas e metas.'),
              for (final template in templates)
                RecordTile(
                  template.title,
                  subtitle: '${number(template.data, 'days')} dias',
                  leading: const Icon(Icons.bolt_outlined),
                  onTap: () => activateChallenge(context, planner, template),
                  trailing: IconButton(
                    tooltip: 'Editar modelo',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () =>
                        editChallenge(context, planner, row: template),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('Ativações'),
              if (runs.isEmpty) const Empty('Nenhum desafio iniciado.'),
              for (final run in runs)
                RecordTile(
                  run.title,
                  subtitle: flag(run.data, 'ended')
                      ? 'Encerrado'
                      : 'Até ${shortDate(civilParse(string(run.data, 'due')))}',
                  trailing: flag(run.data, 'ended')
                      ? null
                      : TextButton(
                          onPressed: () => endChallenge(context, planner, run),
                          child: const Text('Encerrar'),
                        ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

List<String> lines(String text) => text
    .split('\n')
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toList();

Future<void> editChallenge(
  BuildContext context,
  Planner planner, {
  Record? row,
}) async {
  await Editor.open<void>(
    context,
    row == null ? 'Novo modelo' : 'Editar modelo',
    (editor) => [
      editor.input(
        'title',
        'Título',
        initial: row?.title ?? '',
        required: true,
      ),
      editor.integerField(
        'days',
        'Duração em dias',
        number(row?.data ?? {}, 'days', 7),
        min: 1,
        max: 365,
      ),
      editor.input(
        'tasks',
        'Tarefas diárias, uma por linha',
        initial: (row?.data['tasks'] as List? ?? []).join('\n'),
        lines: 4,
      ),
      editor.input(
        'goals',
        'Metas, uma por linha',
        initial: (row?.data['goals'] as List? ?? []).join('\n'),
        lines: 3,
      ),
    ],
    (editor) async {
      final tasks = lines(editor.text('tasks'));
      final goals = lines(editor.text('goals'));
      if (tasks.length + goals.length > 40 || tasks.isEmpty && goals.isEmpty) {
        throw const FormatException('Inclua entre 1 e 40 tarefas ou metas.');
      }
      await planner.save('challengeTemplate', row?.id ?? uuid.v4(), {
        'title': editor.text('title'),
        'days': editor.integer('days'),
        'tasks': tasks,
        'goals': goals,
      });
      if (editor.mounted) editor.close();
    },
  );
}

Future<void> activateChallenge(
  BuildContext context,
  Planner planner,
  Record template,
) async {
  final existing = planner
      .kind('challenge')
      .where((run) => run.data['templateId'] == template.id)
      .toList();
  if (existing.any((run) => !flag(run.data, 'ended'))) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Já existe uma ativação em andamento.')),
    );
    return;
  }
  final tasks = (template.data['tasks'] as List? ?? []).cast<String>();
  final goals = (template.data['goals'] as List? ?? []).cast<String>();
  final days = number(template.data, 'days');
  if (!await confirm(
    context,
    'Iniciar ${template.title}?',
    '$days dias\n\nTarefas diárias\n${tasks.isEmpty ? 'Nenhuma' : tasks.join('\n')}'
        '\n\nMetas\n${goals.isEmpty ? 'Nenhuma' : goals.join('\n')}',
    'Iniciar desafio',
  )) {
    return;
  }
  final current = planner
      .kind('challenge')
      .where((run) => run.data['templateId'] == template.id)
      .toList();
  if (current.any((run) => !flag(run.data, 'ended'))) return;
  final id = idFor('challenge/${template.id}/${current.length + 1}');
  final startDay = planner.today;
  final start = dateKey(startDay);
  final end = dateKey(plusDays(startDay, days - 1));
  final stop = dateKey(plusDays(startDay, days));
  await planner.submit([
    Change(id, 'challenge', {
      'title': template.title,
      'templateId': template.id,
      'date': start,
      'due': end,
      'ended': false,
    }),
    for (var i = 0; i < tasks.length; i++)
      Change(idFor('$id/task/$i'), 'task', {
        'title': tasks[i],
        'challengeId': id,
        'schedules': [
          {
            'from': start,
            'anchor': start,
            'frequency': 'daily',
            'mode': 'check',
            'target': 1,
          },
          {'from': stop, 'anchor': start, 'paused': true},
        ],
      }),
    for (var i = 0; i < goals.length; i++)
      Change(idFor('$id/goal/$i'), 'goal', {
        'title': goals[i],
        'challengeId': id,
        'start': start,
        'due': end,
        'difficulty': 1,
        'period': 'once',
      }),
  ]);
}

Future<void> endChallenge(
  BuildContext context,
  Planner planner,
  Record row,
) async {
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Encerrar desafio'),
      content: const Text(
        'O histórico e o XP serão preservados. Escolha o que fazer com as tarefas futuras.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, 'keep'),
          child: const Text('Manter tarefas'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, 'stop'),
          child: const Text('Parar tarefas futuras'),
        ),
      ],
    ),
  );
  if (choice == null) return;
  final nextDay = plusDays(planner.today, 1);
  await planner.submit([
    Change(row.id, row.kind, {
      'ended': true,
      'endedOn': dateKey(planner.today),
    }),
    if (choice == 'stop')
      for (final task
          in planner
              .kind('task')
              .where((task) => task.data['challengeId'] == row.id))
        Change(task.id, task.kind, {
          'schedules': replaceSchedule(task, {
            ...scheduleOn(task, nextDay),
            'from': dateKey(nextDay),
            'paused': true,
          }),
        }),
  ]);
}

class HabitsPage extends StatelessWidget {
  const HabitsPage(this.planner, {super.key});
  final Planner planner;
  @override
  Widget build(BuildContext context) {
    final habits = planner.kind('habit').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          'Hábitos a reduzir',
          action: addButton('Novo hábito', () => editHabit(context, planner)),
        ),
        if (habits.isEmpty)
          const Panel(child: Empty('Registre um hábito que deseja reduzir.')),
        for (final habit in habits)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Panel(child: HabitCard(planner, habit)),
          ),
      ],
    );
  }
}

class HabitCard extends StatelessWidget {
  const HabitCard(this.planner, this.habit, {super.key});
  final Planner planner;
  final Record habit;
  @override
  Widget build(BuildContext context) {
    final logs =
        planner
            .kind('habitLog')
            .where((log) => log.data['habitId'] == habit.id)
            .toList()
          ..sort(
            (a, b) => string(b.data, 'date').compareTo(string(a.data, 'date')),
          );
    final last = civilParse(
      string(logs.firstOrNull?.data ?? habit.data, 'date'),
    );
    final delta = planner.today.difference(last).inDays.clamp(0, 99999);
    final milestone = [
      1,
      3,
      7,
      14,
      30,
      60,
      90,
    ].where((days) => days <= delta).lastOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(
          habit.title,
          action: IconButton(
            tooltip: 'Editar hábito',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => editHabit(context, planner, row: habit),
          ),
        ),
        if (flag(habit.data, 'showCount'))
          Text('$delta dias desde o último registro'),
        if (milestone != null) Text('Marco alcançado · $milestone dias'),
        for (final log in logs)
          RecordTile(
            DateFormatDay.of(civilParse(string(log.data, 'date'))),
            subtitle:
                '${string(log.data, 'context')}\nPróxima ação · ${string(log.data, 'next')}',
            onTap: () => logHabit(context, planner, habit, row: log),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Registrar ocorrência'),
            onPressed: () => logHabit(context, planner, habit),
          ),
        ),
      ],
    );
  }
}

Future<void> editHabit(BuildContext context, Planner planner, {Record? row}) =>
    Editor.open<void>(
      context,
      row == null ? 'Novo hábito' : 'Editar hábito',
      (editor) => [
        editor.input(
          'title',
          'Nome privado',
          initial: row?.title ?? '',
          required: true,
        ),
        editor.toggle(
          'showCount',
          'Mostrar contagem de dias',
          flag(row?.data ?? {}, 'showCount'),
        ),
      ],
      (editor) async {
        await planner.save('habit', row?.id ?? uuid.v4(), {
          'title': editor.text('title'),
          'showCount': editor.value('showCount', false),
          'date': string(row?.data ?? {}, 'date', dateKey(planner.today)),
        });
        if (editor.mounted) editor.close();
      },
    );

Future<void> logHabit(
  BuildContext context,
  Planner planner,
  Record habit, {
  Record? row,
}) {
  final day =
      DateTime.tryParse(string(row?.data ?? {}, 'date')) ?? planner.today;
  return Editor.open<void>(
    context,
    'Registrar ocorrência',
    (editor) => [
      editor.date('date', 'Dia', day),
      editor.input(
        'context',
        'O que aconteceu?',
        initial: string(row?.data ?? {}, 'context'),
        required: true,
        lines: 3,
      ),
      editor.input(
        'next',
        'Próxima ação',
        initial: string(row?.data ?? {}, 'next'),
        required: true,
        lines: 2,
      ),
    ],
    (editor) async {
      await planner.save('habitLog', row?.id ?? uuid.v4(), {
        'title': habit.title,
        'habitId': habit.id,
        'date': dateKey(editor.value('date', day)),
        'context': editor.text('context'),
        'next': editor.text('next'),
      });
      if (editor.mounted) editor.close();
    },
  );
}

class ProfilesPage extends StatelessWidget {
  const ProfilesPage(this.planner, {super.key});
  final Planner planner;
  @override
  Widget build(BuildContext context) {
    final profiles = planner.kind('profile').toList();
    final logs = planner.kind('reflection').toList()
      ..sort(
        (a, b) => string(b.data, 'date').compareTo(string(a.data, 'date')),
      );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          'Perfis pessoais',
          action: addButton('Novo perfil', () => editProfile(context, planner)),
        ),
        if (profiles.isEmpty)
          const Panel(
            child: Empty('Crie um perfil para usar nas reflexões diárias.'),
          ),
        if (profiles.isNotEmpty)
          Panel(
            child: Column(
              children: [
                for (final profile in profiles)
                  RecordTile(
                    profile.title,
                    leading: FutureBuilder(
                      future: planner.profileImage(profile),
                      builder: (context, snapshot) => snapshot.hasData
                          ? CircleAvatar(
                              backgroundImage: MemoryImage(snapshot.data!),
                            )
                          : const CircleAvatar(
                              child: Icon(Icons.person_outline),
                            ),
                    ),
                    subtitle:
                        '${logs.where((log) => log.data['profileId'] == profile.id).length} reflexões',
                    onTap: () => editProfile(context, planner, row: profile),
                  ),
                TextButton.icon(
                  onPressed: () => reflect(context, planner, planner.today),
                  icon: const Icon(Icons.edit_note),
                  label: const Text('Refletir hoje'),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('Histórico'),
              if (logs.isEmpty) const Empty('Suas reflexões aparecerão aqui.'),
              for (final log in logs)
                RecordTile(
                  log.title,
                  subtitle:
                      '${shortDate(civilParse(string(log.data, 'date')))} · ${string(log.data, 'text')}',
                  onTap: () => reflect(
                    context,
                    planner,
                    civilParse(string(log.data, 'date')),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<void> editProfile(
  BuildContext context,
  Planner planner, {
  Record? row,
}) => Editor.open<void>(
  context,
  'Perfil pessoal',
  (editor) => [
    editor.input('name', 'Nome', initial: row?.title ?? '', required: true),
    OutlinedButton.icon(
      icon: const Icon(Icons.image_outlined),
      label: Text(editor.value<String>('fileName', 'Escolher imagem')),
      onPressed: () async {
        final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
          withData: true,
        );
        final file = picked?.files.single;
        if (!editor.mounted || file == null) return;
        if (file.size > 1048576 || file.bytes == null) {
          ScaffoldMessenger.of(editor.context).showSnackBar(
            const SnackBar(content: Text('Escolha uma imagem de até 1 MB.')),
          );
          return;
        }
        editor.put('file', file);
        editor.put('fileName', file.name);
      },
    ),
  ],
  (editor) async {
    final image = editor.value<PlatformFile?>('file', null);
    final extension = image?.extension?.toLowerCase();
    final mime = extension == 'png'
        ? 'image/png'
        : extension == 'webp'
        ? 'image/webp'
        : 'image/jpeg';
    final account = planner.account.split(':').last;
    final path = '$account/${uuid.v4()}.$extension';
    await planner.save('profile', row?.id ?? uuid.v4(), {
      'title': editor.text('name'),
      if (image != null) ...{
        'imagePath': path,
        'imageMime': mime,
        'imageUpload': base64Encode(image.bytes!),
      },
    });
    if (editor.mounted) editor.close();
  },
);

Future<void> reflect(BuildContext context, Planner planner, DateTime day) {
  final profiles = {
    for (final profile in planner.kind('profile')) profile.id: profile.title,
  };
  final id = idFor('reflection/${dateKey(day)}');
  final row = planner.byId(id);
  if (profiles.isEmpty) return Future.value();
  final initial = string(row?.data ?? {}, 'profileId');
  return Editor.open<void>(
    context,
    'Reflexão · ${shortDate(day)}',
    (editor) => [
      editor.select(
        'profile',
        'Perfil escolhido',
        profiles.containsKey(initial) ? initial : profiles.keys.first,
        profiles,
      ),
      editor.input(
        'text',
        'Como você agiu hoje?',
        initial: string(row?.data ?? {}, 'text'),
        required: true,
        lines: 4,
      ),
    ],
    (editor) async {
      final selected = editor.value('profile', profiles.keys.first);
      await planner.save('reflection', id, {
        'title': profiles[selected],
        'profileId': selected,
        'date': dateKey(day),
        'text': editor.text('text'),
      });
      if (editor.mounted) editor.close();
    },
  );
}

class PausePage extends StatefulWidget {
  const PausePage(this.planner, {super.key});
  final Planner planner;
  @override
  State<PausePage> createState() => _PausePageState();
}

class _PausePageState extends State<PausePage> {
  late final Timer clock;
  final id = idFor('local/pause');
  bool started = false;

  @override
  void initState() {
    super.initState();
    clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final planner = widget.planner;
    final data = planner.byId(id)?.data ?? {};
    final duration = number(data, 'minutes', 2) * 60;
    final seconds = (duration - timerSeconds(data)).clamp(0, duration);
    final running = string(data, 'timerStarted').isNotEmpty && seconds > 0;
    final used =
        started ||
        string(data, 'timerStarted').isNotEmpty ||
        number(data, 'timerSeconds') > 0;
    final intensity = number(data, 'intensity', 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeading('Pausa guiada'),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Section(
                'Um momento para respirar',
                action: IconButton(
                  tooltip: 'Editar pausa',
                  icon: const Icon(Icons.tune),
                  onPressed: () => Editor.open<void>(
                    context,
                    'Configurar pausa',
                    (editor) => [
                      editor.integerField(
                        'minutes',
                        'Minutos',
                        number(data, 'minutes', 2),
                        min: 1,
                        max: 15,
                      ),
                      editor.input(
                        'reminder',
                        'Meu lembrete',
                        initial: string(data, 'reminder'),
                        lines: 3,
                      ),
                      editor.input(
                        'alternative',
                        'Ação alternativa',
                        initial: string(data, 'alternative'),
                      ),
                    ],
                    (editor) async {
                      await planner.save('pause', id, {
                        'minutes': editor.integer('minutes'),
                        'reminder': editor.text('reminder'),
                        'alternative': editor.text('alternative'),
                        'timerStarted': '',
                        'timerSeconds': 0,
                      });
                      if (editor.mounted) editor.close();
                    },
                  ),
                ),
              ),
              Text(
                '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
                style: Theme.of(context).textTheme.displaySmall,
              ),
              if (used && seconds == 0) const Text('Pausa concluída.'),
              if (string(data, 'reminder').isNotEmpty)
                Text(string(data, 'reminder')),
              if (string(data, 'alternative').isNotEmpty)
                Text('Próxima ação · ${string(data, 'alternative')}'),
              const SizedBox(height: 16),
              Wrap(
                spacing: 9,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () {
                      setState(() => started = true);
                      planner.save(
                        'pause',
                        id,
                        running
                            ? {
                                'timerStarted': '',
                                'timerSeconds': timerSeconds(data),
                              }
                            : {
                                'timerStarted': DateTime.now()
                                    .toUtc()
                                    .toIso8601String(),
                                if (seconds == 0) 'timerSeconds': 0,
                              },
                      );
                    },
                    icon: Icon(running ? Icons.pause : Icons.play_arrow),
                    label: Text(running ? 'Pausar' : 'Iniciar pausa'),
                  ),
                  if (used)
                    OutlinedButton(
                      onPressed: () {
                        setState(() => started = false);
                        planner.save('pause', id, {
                          'timerStarted': '',
                          'timerSeconds': 0,
                        });
                      },
                      child: const Text('Reiniciar'),
                    ),
                ],
              ),
              const SizedBox(height: 19),
              const Text('Intensidade do impulso (opcional)'),
              Wrap(
                spacing: 7,
                children: [
                  for (var level = 0; level <= 5; level++)
                    ChoiceChip(
                      label: Text(level == 0 ? 'Sem registro' : '$level'),
                      selected: intensity == level,
                      onSelected: (_) =>
                          planner.save('pause', id, {'intensity': level}),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
