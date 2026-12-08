import 'package:material_ui/material_ui.dart';

import 'checklist.dart';
import 'domain.dart';
import 'planner.dart';
import 'widgets.dart';

String goalRunId(Record goal, DateTime day) {
  final period = string(goal.data, 'period', 'once');
  return idFor(
    'goal/${goal.id}/${period == 'once' ? 'single' : dateKey(cycleStart(day, period))}',
  );
}

DateTime goalDeadline(Record goal, DateTime day) {
  final period = string(goal.data, 'period', 'once');
  return period == 'once'
      ? civilParse(string(goal.data, 'due'))
      : cycleEnd(day, period);
}

class GoalsPage extends StatelessWidget {
  const GoalsPage(this.planner, {super.key});
  final Planner planner;

  @override
  Widget build(BuildContext context) {
    final goals = planner.kind('goal').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          'Metas',
          action: addButton('Nova meta', () => editGoal(context, planner)),
        ),
        if (goals.isEmpty)
          const Panel(
            child: Empty(
              'Crie uma meta e divida em etapas.',
              icon: Icons.flag_outlined,
            ),
          ),
        for (final goal in goals)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Panel(child: GoalTile(planner, goal)),
          ),
      ],
    );
  }
}

class GoalTile extends StatelessWidget {
  const GoalTile(this.planner, this.goal, {super.key});
  final Planner planner;
  final Record goal;

  @override
  Widget build(BuildContext context) {
    final run = planner.byId(goalRunId(goal, planner.today));
    final steps = jsonRows(goal.data['steps']);
    final checked = (run?.data['checked'] as List? ?? []);
    final count = steps.where((step) => checked.contains(step['id'])).length;
    final done = flag(run?.data ?? {}, 'done');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RecordTile(
          goal.title,
          leading: const Icon(Icons.flag_outlined),
          subtitle: done
              ? 'Finalizada · ${run?.xp ?? 0} XP'
              : '${shortDate(goalDeadline(goal, planner.today))} · $count de ${steps.length} etapas',
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openGoal(context, planner, goal),
        ),
        if (steps.isNotEmpty)
          LinearProgressIndicator(
            borderRadius: BorderRadius.circular(8),
            value: count / steps.length,
            minHeight: 6,
          ),
      ],
    );
  }
}

Future<void> editGoal(
  BuildContext context,
  Planner planner, {
  Record? goal,
}) async {
  final data = goal?.data ?? {};
  final initialSteps = jsonRows(data['steps']);
  final due =
      DateTime.tryParse(string(data, 'due')) ?? plusDays(planner.today, 7);
  final links = {
    '': 'Sem vínculo',
    for (final task in planner.kind('task')) task.id: task.title,
  };
  final oldLink = string(data, 'taskId');
  await Editor.open<void>(
    context,
    goal == null ? 'Nova meta' : 'Editar meta',
    (editor) => [
      editor.input(
        'title',
        'Título',
        initial: string(data, 'title'),
        required: true,
      ),
      editor.input(
        'description',
        'Descrição',
        initial: string(data, 'description'),
        lines: 2,
      ),
      editor.select(
        'difficulty',
        'Dificuldade',
        number(data, 'difficulty', 1),
        const {1: 'Leve · 20 XP', 2: 'Média · 40 XP', 3: 'Alta · 60 XP'},
      ),
      editor.select('period', 'Ciclo', string(data, 'period', 'once'), periods),
      if (editor.value('period', 'once') == 'once')
        editor.date('due', 'Prazo', due),
      editor.select(
        'taskId',
        'Tarefa vinculada',
        links.containsKey(oldLink) ? oldLink : '',
        links,
      ),
      ...orderedSteps(editor, initialSteps),
    ],
    (editor) async {
      final steps = editor.value('steps', initialSteps);
      final period = editor.value('period', 'once');
      await planner.save('goal', goal?.id ?? uuid.v4(), {
        'title': editor.text('title'),
        'description': editor.text('description'),
        'difficulty': editor.value('difficulty', 1),
        'period': period,
        'due': dateKey(editor.value('due', due)),
        'start': string(data, 'start', dateKey(planner.today)),
        'taskId': editor.value('taskId', ''),
        'steps': steps,
      });
      if (editor.mounted) editor.close();
    },
  );
}

List<Widget> orderedSteps(EditorState editor, List<Json> initial) {
  final steps = editor.value('steps', initial);
  void move(int index, int to) {
    final list = [...steps];
    list.insert(to, list.removeAt(index));
    editor.put('steps', list);
  }

  return [
    for (var i = 0; i < steps.length; i++)
      Row(
        children: [
          Expanded(child: Text(steps[i]['title'] as String)),
          IconButton(
            tooltip: 'Subir etapa',
            onPressed: i > 0 ? () => move(i, i - 1) : null,
            icon: const Icon(Icons.arrow_upward),
          ),
          IconButton(
            tooltip: 'Descer etapa',
            onPressed: i + 1 < steps.length ? () => move(i, i + 1) : null,
            icon: const Icon(Icons.arrow_downward),
          ),
          IconButton(
            tooltip: 'Remover etapa',
            onPressed: () => editor.put('steps', [...steps]..removeAt(i)),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: editor.input('step', 'Nova etapa')),
        IconButton(
          tooltip: 'Adicionar etapa',
          onPressed: () {
            final text = editor.text('step');
            if (text.isEmpty) return;
            editor.controls['step']!.clear();
            editor.put('steps', [
              ...steps,
              {'id': uuid.v4(), 'title': text},
            ]);
          },
          icon: const Icon(Icons.add_circle_outline),
        ),
      ],
    ),
  ];
}

Future<void> openGoal(
  BuildContext context,
  Planner planner,
  Record goal,
) async {
  final day = planner.today;
  final id = goalRunId(goal, day);
  final period = string(goal.data, 'period', 'once');
  await showDialog<void>(
    context: context,
    builder: (context) => ListenableBuilder(
      listenable: planner,
      builder: (context, _) {
        final current = planner.byId(goal.id) ?? goal;
        final currentRun = planner.byId(id);
        final previousRuns = planner
            .kind('goalRun')
            .where(
              (row) =>
                  row.id != id &&
                  string(row.data, 'goalId') == goal.id &&
                  flag(row.data, 'done'),
            )
            .toList();
        final checked = (currentRun?.data['checked'] as List? ?? [])
            .cast<String>();
        final steps = jsonRows(current.data['steps']);
        final done = flag(currentRun?.data ?? {}, 'done');
        Future<void> save(List<String> selection, bool complete) =>
            planner.save('goalRun', id, {
              'title': current.title,
              'goalId': goal.id,
              'date': dateKey(day),
              'period': period,
              'checked': selection,
              'done': complete,
              'difficulty': number(
                currentRun?.data ?? {},
                'difficulty',
                number(current.data, 'difficulty', 1),
              ),
            });
        return AlertDialog(
          title: Text(current.title),
          content: SizedBox(
            width: 430,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Prazo · ${DateFormatDay.of(goalDeadline(current, day))}',
                  ),
                  if (current.data['description'] case final String description
                      when description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(description),
                    ),
                  if (planner.byId(string(current.data, 'taskId'))
                      case final Record task)
                    RecordTile(
                      task.title,
                      subtitle: 'Tarefa vinculada',
                      onTap: () => openCheck(context, planner, task, day),
                    ),
                  for (final step in steps)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(string(step, 'title')),
                      value: checked.contains(step['id']),
                      onChanged: done
                          ? null
                          : (selected) {
                              final key = string(step, 'id');
                              save(
                                selected == true
                                      ? [...checked, key]
                                      : [...checked]
                                  ..remove(key),
                                false,
                              );
                            },
                    ),
                  if (previousRuns.isNotEmpty) ...[
                    const Divider(),
                    const Text('Ciclos finalizados'),
                    for (final history in previousRuns)
                      Text(
                        '${DateFormatDay.of(civilParse(string(history.data, 'date')))} · ${history.xp} XP',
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
            TextButton(
              onPressed: () => editGoal(context, planner, goal: current),
              child: const Text('Editar'),
            ),
            FilledButton(
              onPressed: () => save(checked, !done),
              child: Text(done ? 'Reabrir' : 'Finalizar meta'),
            ),
          ],
        );
      },
    ),
  );
}

class JournalPage extends StatefulWidget {
  const JournalPage(this.planner, {super.key});
  final Planner planner;
  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> {
  bool moodView = false;
  DateTime? month;

  @override
  Widget build(BuildContext context) {
    final planner = widget.planner;
    final entries = planner.kind('journal').toList()
      ..sort(
        (a, b) => string(b.data, 'date').compareTo(string(a.data, 'date')),
      );
    final selected = month ?? planner.today;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          'Diário',
          action: addButton(
            'Escrever hoje',
            () => editJournal(context, planner, planner.today),
          ),
        ),
        Wrap(
          spacing: 9,
          children: [
            ChoiceChip(
              label: const Text('Entradas'),
              selected: !moodView,
              onSelected: (_) => setState(() => moodView = false),
            ),
            ChoiceChip(
              label: const Text('Calendário de humor'),
              selected: moodView,
              onSelected: (_) => setState(() => moodView = true),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final day = await showDatePicker(
                  context: context,
                  initialDate: planner.today,
                  firstDate: DateTime(1900),
                  lastDate: planner.today,
                );
                if (context.mounted && day != null) {
                  await editJournal(context, planner, civil(day));
                }
              },
              icon: const Icon(Icons.edit_calendar_outlined),
              label: const Text('Escolher data'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Panel(
          child: moodView
              ? Column(
                  children: [
                    MonthControls(
                      selected,
                      (delta) => setState(
                        () => month = DateTime.utc(
                          selected.year,
                          selected.month + delta,
                        ),
                      ),
                    ),
                    MonthGrid(
                      selected,
                      selected,
                      (day) => editJournal(context, planner, day),
                      dots: (day) {
                        final entry = planner.byId(
                          idFor('journal/${dateKey(day)}'),
                        );
                        return entry == null
                            ? []
                            : [moodColors[number(entry.data, 'mood', 2)]];
                      },
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      children: [
                        for (var i = 0; i < moods.length; i++)
                          Chip(
                            avatar: CircleAvatar(
                              backgroundColor: moodColors[i],
                              radius: 5,
                            ),
                            label: Text(moods[i]),
                          ),
                      ],
                    ),
                  ],
                )
              : Column(
                  children: [
                    if (entries.isEmpty)
                      const Empty(
                        'Escreva sobre seu dia e registre como se sentiu.',
                      ),
                    for (final row in entries)
                      RecordTile(
                        '${DateFormatDay.of(civilParse(string(row.data, 'date')))} · ${moods[number(row.data, 'mood', 2)]}',
                        subtitle: (string(row.data, 'text').split('\n').first),
                        onTap: () => editJournal(
                          context,
                          planner,
                          civilParse(string(row.data, 'date')),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

const moodColors = [
  Color(0xff4aa47b),
  Color(0xff8cac47),
  Color(0xff7086c6),
  Color(0xffda9653),
  Color(0xffbc5b84),
];

Future<void> editJournal(
  BuildContext context,
  Planner planner,
  DateTime day,
) async {
  if (day.isAfter(planner.today)) return;
  final key = dateKey(day);
  final id = idFor('journal/$key');
  final row = planner.byId(id);
  final data = row?.data ?? {};
  await Editor.open<void>(
    context,
    'Diário · ${shortDate(day)}',
    (editor) => [
      editor.select('mood', 'Humor', number(data, 'mood', 2), moods.asMap()),
      editor.input(
        'text',
        'Como foi o dia?',
        initial: string(data, 'text'),
        required: true,
        lines: 5,
      ),
      editor.input(
        'gratitude',
        'Gratidão (opcional)',
        initial: string(data, 'gratitude'),
        lines: 2,
      ),
    ],
    (editor) async {
      await planner.save('journal', id, {
        'title': 'Diário',
        'date': key,
        'mood': editor.value('mood', 2),
        'text': editor.text('text'),
        'gratitude': editor.text('gratitude'),
      });
      if (editor.mounted) editor.close();
    },
  );
}

List<Record> routineBlocks(Planner planner, DateTime day) =>
    planner
        .kind('routine')
        .where((row) => number(row.data, 'weekday') == day.weekday)
        .toList()
      ..sort(
        (a, b) => string(a.data, 'start').compareTo(string(b.data, 'start')),
      );

List<Record> routineActual(Planner planner, DateTime day) =>
    planner
        .kind('routineLog')
        .where((row) => string(row.data, 'date') == dateKey(day))
        .toList()
      ..sort(
        (a, b) => string(a.data, 'start').compareTo(string(b.data, 'start')),
      );

class RoutinePage extends StatefulWidget {
  const RoutinePage(this.planner, {super.key});
  final Planner planner;
  @override
  State<RoutinePage> createState() => _RoutinePageState();
}

class _RoutinePageState extends State<RoutinePage> {
  DateTime? selected;
  bool actual = false;

  @override
  Widget build(BuildContext context) {
    final planner = widget.planner;
    final day = selected ?? planner.today;
    final start = weekStart(day);
    final blocks = actual
        ? routineActual(planner, day)
        : routineBlocks(planner, day);
    var freeFrom = '00:00';
    final rows = <Widget>[];
    for (final block in blocks) {
      final begin = string(block.data, 'start');
      final finish = string(block.data, 'end');
      if (freeFrom.compareTo(begin) < 0) rows.add(FreeBlock(freeFrom, begin));
      final conflict = freeFrom.compareTo(begin) > 0;
      rows.add(
        RecordTile(
          block.title,
          subtitle:
              '$begin–$finish · ${string(block.data, 'category')}${conflict ? ' · Horário sobreposto' : ''}',
          leading: Icon(
            conflict ? Icons.warning_amber_rounded : Icons.schedule_rounded,
          ),
          onTap: () =>
              editRoutine(context, planner, day, row: block, actual: actual),
          trailing: PopupMenuButton<String>(
            onSelected: (value) async {
              if (value == 'copy') {
                await editRoutine(
                  context,
                  planner,
                  day,
                  row: block,
                  actual: actual,
                  duplicate: true,
                );
              } else if (value == 'log') {
                await editRoutine(
                  context,
                  planner,
                  day,
                  row: block,
                  actual: true,
                  duplicate: true,
                );
              } else if (await confirm(
                context,
                'Excluir bloco?',
                block.title,
                'Excluir',
              )) {
                await planner.delete(block);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'copy', child: Text('Duplicar')),
              if (!actual)
                const PopupMenuItem(
                  value: 'log',
                  child: Text('Registrar no dia'),
                ),
              const PopupMenuItem(value: 'delete', child: Text('Excluir')),
            ],
          ),
        ),
      );
      if (finish.compareTo(freeFrom) > 0) freeFrom = finish;
    }
    if (freeFrom != '24:00') rows.add(FreeBlock(freeFrom, '24:00'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          'Rotina',
          subtitle: longDate(day),
          action: addButton(
            actual ? 'Registrar bloco' : 'Novo bloco',
            () => editRoutine(context, planner, day, actual: actual),
          ),
        ),
        Row(
          children: [
            IconButton(
              tooltip: 'Semana anterior',
              onPressed: () => setState(() => selected = plusDays(day, -7)),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Wrap(
                spacing: 5,
                children: [
                  for (var i = 0; i < 7; i++)
                    ChoiceChip(
                      label: Text(weekdayLabels[i]),
                      selected: i + 1 == day.weekday,
                      onSelected: (_) =>
                          setState(() => selected = plusDays(start, i)),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Próxima semana',
              onPressed: () => setState(() => selected = plusDays(day, 7)),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Wrap(
          spacing: 10,
          children: [
            ChoiceChip(
              label: const Text('Planejado'),
              selected: !actual,
              onSelected: (_) => setState(() => actual = false),
            ),
            ChoiceChip(
              label: const Text('Registrado'),
              selected: actual,
              onSelected: (_) => setState(() => actual = true),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Panel(child: Column(children: rows)),
      ],
    );
  }
}

class FreeBlock extends StatelessWidget {
  const FreeBlock(this.start, this.end, {super.key});
  final String start;
  final String end;
  @override
  Widget build(BuildContext context) => RecordTile(
    'Tempo livre',
    leading: const Icon(Icons.more_horiz),
    subtitle: '$start–$end',
  );
}

Future<void> editRoutine(
  BuildContext context,
  Planner planner,
  DateTime day, {
  Record? row,
  bool actual = false,
  bool duplicate = false,
}) async {
  final data = row?.data ?? {};
  final weekday = number(data, 'weekday', day.weekday);
  final initialDate = DateTime.tryParse(string(data, 'date')) ?? day;
  await Editor.open<void>(
    context,
    duplicate
        ? 'Duplicar ou registrar bloco'
        : row == null
        ? 'Novo bloco'
        : 'Editar bloco',
    (editor) => [
      editor.input(
        'title',
        'Título',
        initial: string(data, 'title'),
        required: true,
      ),
      editor.input(
        'category',
        'Categoria',
        initial: string(data, 'category'),
        required: true,
      ),
      if (actual)
        editor.date('date', 'Dia', initialDate)
      else
        editor.select('weekday', 'Dia da semana', weekday, {
          for (var i = 1; i <= 7; i++) i: weekdayLabels[i - 1],
        }),
      editor.time('start', 'Início', string(data, 'start', '09:00')),
      editor.time('end', 'Fim', string(data, 'end', '10:00')),
    ],
    (editor) async {
      final start = editor.value('start', '09:00');
      final end = editor.value('end', '10:00');
      if (start.compareTo(end) >= 0) {
        throw const FormatException('O fim precisa ser depois do início.');
      }
      final chosen = editor.value('date', initialDate);
      final chosenWeekday = editor.value('weekday', weekday);
      final id = duplicate ? uuid.v4() : row?.id ?? uuid.v4();
      final weekdayRecords = actual
          ? routineActual(planner, chosen)
          : routineBlocks(planner, plusDays(weekStart(day), chosenWeekday - 1));
      final conflict = weekdayRecords
          .where(
            (block) =>
                block.id != id &&
                string(block.data, 'start').compareTo(end) < 0 &&
                string(block.data, 'end').compareTo(start) > 0,
          )
          .firstOrNull;
      if (conflict != null &&
          !await confirm(
            editor.context,
            'Horário sobreposto',
            'O bloco coincide com “${conflict.title}”. Volte para ajustar os horários ou salve a sobreposição.',
            'Manter horários',
          )) {
        return;
      }
      await planner.save(actual ? 'routineLog' : 'routine', id, {
        'title': editor.text('title'),
        'category': editor.text('category'),
        'start': start,
        'end': end,
        if (actual) 'date': dateKey(chosen) else 'weekday': chosenWeekday,
        if (actual && row?.kind == 'routine') 'routineId': row!.id,
      });
      if (editor.mounted) editor.close();
    },
  );
}

class MonthControls extends StatelessWidget {
  const MonthControls(this.month, this.move, {this.label, super.key});
  final DateTime month;
  final ValueChanged<int> move;
  final String? label;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Anterior',
        onPressed: () => move(-1),
        icon: const Icon(Icons.chevron_left),
      ),
      Expanded(
        child: Text(
          label ?? monthLabel(month),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      IconButton(
        tooltip: 'Próximo',
        onPressed: () => move(1),
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
}

class MonthGrid extends StatelessWidget {
  const MonthGrid(
    this.month,
    this.selected,
    this.onDay, {
    required this.dots,
    super.key,
  });
  final DateTime month;
  final DateTime selected;
  final ValueChanged<DateTime> onDay;
  final List<Color> Function(DateTime) dots;

  @override
  Widget build(BuildContext context) {
    final start = weekStart(DateTime.utc(month.year, month.month));
    final colors = Theme.of(context).colorScheme;
    final end = DateTime.utc(month.year, month.month + 1, 0);
    final weeks = (end.difference(start).inDays + 7) ~/ 7;
    return Column(
      children: [
        Row(
          children: weekdayLabels
              .map(
                (name) => Expanded(
                  child: Center(
                    child: Text(
                      name,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 8),
        for (var week = 0; week < weeks; week++)
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final day = plusDays(start, week * 7 + i);
                      final active = day == selected;
                      final dateDots = dots(day);
                      return Semantics(
                        label: DateFormatDay.of(day),
                        selected: active,
                        button: true,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => onDay(day),
                          child: Container(
                            height: 43,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: active ? colors.primaryContainer : null,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '${day.day}',
                                  style: TextStyle(
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: day.month == month.month
                                        ? colors.onSurface
                                        : colors.outline,
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (final dot in dateDots.take(3))
                                      Container(
                                        width: 5,
                                        height: 5,
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: dot,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
