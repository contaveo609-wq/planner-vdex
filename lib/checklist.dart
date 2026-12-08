import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'domain.dart';
import 'planner.dart';
import 'widgets.dart';

String checkId(Record task, DateTime day) =>
    idFor('check/${task.id}/${dateKey(day)}');
Record? checkOn(Planner planner, Record task, DateTime day) =>
    planner.byId(checkId(task, day));

Json taskPlan(Planner planner, Record task, DateTime day) {
  final override = jsonMap(checkOn(planner, task, day)?.data['override']);
  return override.isEmpty ? scheduleOn(task, day) : override;
}

bool dueTask(Planner planner, Record task, DateTime day) =>
    checklistDue(taskPlan(planner, task, day), day);

int quotaCount(Planner planner, Record task, DateTime day) {
  final start = dateKey(weekStart(day));
  final end = dateKey(plusDays(weekStart(day), 7));
  return planner
      .kind('check')
      .where(
        (row) =>
            string(row.data, 'taskId') == task.id &&
            string(row.data, 'date').compareTo(start) >= 0 &&
            string(row.data, 'date').compareTo(end) < 0 &&
            number(row.data, 'actual') >= number(row.data, 'target', 1),
      )
      .length;
}

class ChecklistPage extends StatefulWidget {
  const ChecklistPage(this.planner, {this.initialDay, super.key});
  final Planner planner;
  final DateTime? initialDay;
  @override
  State<ChecklistPage> createState() => _ChecklistPageState();
}

class _ChecklistPageState extends State<ChecklistPage> {
  DateTime? _day;
  bool history = false;

  @override
  void initState() {
    super.initState();
    _day = widget.initialDay;
  }

  @override
  Widget build(BuildContext context) {
    final planner = widget.planner;
    final day = _day ?? planner.today;
    final tasks = planner.kind('task').toList()
      ..sort(
        (a, b) => (dueTask(planner, b, day) ? 1 : 0).compareTo(
          dueTask(planner, a, day) ? 1 : 0,
        ),
      );
    final entries =
        planner
            .kind('check')
            .where(
              (row) =>
                  number(row.data, 'actual') > 0 ||
                  string(row.data, 'timerStarted').isNotEmpty,
            )
            .toList()
          ..sort(
            (a, b) => string(b.data, 'date').compareTo(string(a.data, 'date')),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          'Checklist',
          subtitle: longDate(day),
          action: addButton(
            'Nova tarefa',
            () => editTask(context, planner, day),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Tarefas'),
              selected: !history,
              onSelected: (_) => setState(() => history = false),
            ),
            ChoiceChip(
              label: const Text('Histórico'),
              selected: history,
              onSelected: (_) => setState(() => history = true),
            ),
            if (!history)
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: day,
                    firstDate: DateTime(1900),
                    lastDate: DateTime(2200),
                  );
                  if (picked != null && mounted) {
                    setState(() => _day = civil(picked));
                  }
                },
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(shortDate(day)),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Panel(
          child: history
              ? Column(
                  children: [
                    if (entries.isEmpty)
                      const Empty(
                        'O histórico aparece após o primeiro registro.',
                      ),
                    for (final row in entries)
                      RecordTile(
                        row.title,
                        subtitle:
                            '${DateFormatDay.of(civilParse(string(row.data, 'date')))} · ${row.xp} XP',
                        onTap: () {
                          final task = planner.byId(string(row.data, 'taskId'));
                          if (task != null) {
                            openCheck(
                              context,
                              planner,
                              task,
                              civilParse(string(row.data, 'date')),
                            );
                          }
                        },
                      ),
                  ],
                )
              : Column(
                  children: [
                    if (tasks.isEmpty)
                      const Empty(
                        'Crie uma tarefa para começar.',
                        icon: Icons.checklist,
                      ),
                    for (final task in tasks)
                      CheckTile(planner, task, day, menu: true),
                  ],
                ),
        ),
      ],
    );
  }
}

class CheckTile extends StatelessWidget {
  const CheckTile(
    this.planner,
    this.task,
    this.day, {
    this.menu = false,
    super.key,
  });
  final Planner planner;
  final Record task;
  final DateTime day;
  final bool menu;

  @override
  Widget build(BuildContext context) {
    final row = checkOn(planner, task, day);
    final plan = taskPlan(planner, task, day);
    final target = number(row?.data ?? {}, 'target', number(plan, 'target', 1));
    final done = number(row?.data ?? {}, 'actual') >= target;
    final mode = string(plan, 'mode', string(row?.data ?? {}, 'mode', 'check'));
    final actual = number(row?.data ?? {}, 'actual');
    final scheduled = dueTask(planner, task, day);
    final quota = string(plan, 'frequency') == 'quota' && !flag(plan, 'paused');
    final next = nextChecklistDate(task, day);
    final subtitle = quota
        ? '${quotaCount(planner, task, day)} de ${number(plan, 'every', 1)} nesta semana'
        : !scheduled && row == null
        ? (next == null
              ? 'Sem previsão nesta data'
              : 'Próxima · ${shortDate(next)}')
        : mode == 'duration'
        ? '${actual ~/ 60} de ${target ~/ 60} min'
        : mode == 'amount'
        ? '$actual de $target'
        : done
        ? 'Concluída'
        : 'Pendente';
    return RecordTile(
      row?.title ?? task.title,
      subtitle: subtitle,
      leading: IconButton(
        tooltip: done ? 'Desfazer conclusão' : 'Registrar progresso',
        icon: Icon(
          done ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
          color: Theme.of(context).colorScheme.primary,
        ),
        onPressed: scheduled || quota || row != null
            ? () {
                if (mode == 'check') {
                  saveCheck(planner, task, day, {'actual': done ? 0 : target});
                } else {
                  openCheck(context, planner, task, day);
                }
              }
            : null,
      ),
      onTap: () => openCheck(context, planner, task, day),
      trailing: menu
          ? PopupMenuButton<String>(
              tooltip: 'Opções da tarefa',
              onSelected: (value) {
                if (value == 'remove') {
                  archiveTask(context, planner, task);
                } else {
                  editTask(
                    context,
                    planner,
                    day,
                    task: task,
                    occurrence: value == 'one',
                  );
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'one',
                  child: Text('Editar esta ocorrência'),
                ),
                PopupMenuItem(
                  value: 'series',
                  child: Text('Editar próximas ocorrências'),
                ),
                PopupMenuItem(
                  value: 'remove',
                  child: Text('Parar ocorrências futuras'),
                ),
              ],
            )
          : done
          ? const Icon(Icons.chevron_right)
          : null,
    );
  }
}

Future<void> archiveTask(
  BuildContext context,
  Planner planner,
  Record task,
) async {
  if (!await confirm(
    context,
    'Parar tarefa?',
    'O histórico fica disponível.',
    'Parar',
  )) {
    return;
  }
  final day = dateKey(planner.today);
  await planner.save('task', task.id, {
    'schedules': replaceSchedule(task, {
      ...scheduleOn(task, planner.today),
      'from': day,
      'paused': true,
    }),
  });
}

Future<void> editTask(
  BuildContext context,
  Planner planner,
  DateTime day, {
  Record? task,
  bool occurrence = false,
}) async {
  final current = task == null
      ? <String, dynamic>{}
      : taskPlan(planner, task, day);
  final start = DateTime.tryParse(string(current, 'anchor')) ?? day;
  final weekdays = (current['weekdays'] as List? ?? [day.weekday])
      .cast<int>()
      .toSet();
  final id = task?.id ?? uuid.v4();
  await Editor.open<void>(
    context,
    occurrence
        ? 'Editar ocorrência'
        : task == null
        ? 'Nova tarefa'
        : 'Editar próximas ocorrências',
    (editor) {
      final mode = editor.value('mode', string(current, 'mode', 'check'));
      final frequency = editor.value(
        'frequency',
        string(current, 'frequency', 'daily'),
      );
      final days = editor.value('weekdays', weekdays);
      return [
        editor.input(
          'title',
          'Nome da tarefa',
          initial: task?.title ?? '',
          required: true,
        ),
        if (!occurrence) ...[
          editor.date('anchor', 'Primeira data', start),
          if (task != null)
            editor.date('from', 'Alterar a partir de', planner.today),
          editor.select('frequency', 'Frequência', frequency, frequencies),
          if (frequency == 'days')
            Wrap(
              spacing: 6,
              children: [
                for (var index = 1; index <= 7; index++)
                  FilterChip(
                    label: Text(weekdayLabels[index - 1]),
                    selected: days.contains(index),
                    onSelected: (selected) => editor.put(
                      'weekdays',
                      selected ? {...days, index} : {...days}
                        ..remove(index),
                    ),
                  ),
              ],
            ),
          if (frequency == 'quota' || frequency == 'interval')
            editor.integerField(
              'every',
              frequency == 'quota' ? 'Vezes por semana' : 'Intervalo em dias',
              number(current, 'every', 2),
              min: 1,
              max: frequency == 'quota' ? 7 : 365,
            ),
        ],
        editor.select('mode', 'Tipo de progresso', mode, const {
          'check': 'Marcar',
          'amount': 'Quantidade',
          'duration': 'Duração',
        }),
        if (mode != 'check')
          KeyedSubtree(
            key: ValueKey(mode),
            child: editor.integerField(
              'target.$mode',
              mode == 'duration' ? 'Meta em minutos' : 'Meta em unidades',
              string(current, 'mode') == mode
                  ? number(current, 'target', 1) ~/
                        (mode == 'duration' ? 60 : 1)
                  : mode == 'duration'
                  ? 30
                  : 1,
              min: 1,
              max: 10000,
            ),
          ),
      ];
    },
    (editor) async {
      final mode = editor.value<String>('mode', 'check');
      final frequency = occurrence
          ? 'once'
          : editor.value<String>('frequency', 'daily');
      final from = occurrence
          ? day
          : editor.value(
              'from',
              task == null ? editor.value('anchor', start) : planner.today,
            );
      if (!occurrence && task != null && from.isBefore(planner.today)) {
        throw const FormatException(
          'Escolha hoje ou uma data futura para alterar a série.',
        );
      }
      final days = editor.value('weekdays', weekdays);
      if (frequency == 'days' && days.isEmpty) {
        throw const FormatException('Escolha pelo menos um dia.');
      }
      final target = mode == 'check'
          ? 1
          : editor.integer('target.$mode', 1) * (mode == 'duration' ? 60 : 1);
      final next = {
        'from': dateKey(from),
        'anchor': dateKey(occurrence ? day : editor.value('anchor', start)),
        'frequency': frequency,
        'mode': mode,
        'target': target,
        'every': editor.integer('every', 1),
        'weekdays': days.toList()..sort(),
      };
      if (occurrence && task != null) {
        await saveCheck(planner, task, day, {
          'override': next,
          'title': editor.text('title'),
          'target': target,
          'mode': mode,
        });
      } else {
        await planner.save('task', id, {
          'title': editor.text('title'),
          'schedules': replaceSchedule(task, next),
        });
      }
      if (editor.mounted) editor.close();
    },
  );
}

Future<void> saveCheck(Planner planner, Record task, DateTime day, Json patch) {
  final existing = checkOn(planner, task, day);
  final plan = taskPlan(planner, task, day);
  if (existing != null) return planner.save('check', existing.id, patch);
  return planner.save('check', checkId(task, day), {
    'title': task.title,
    'taskId': task.id,
    'date': dateKey(day),
    'target': number(plan, 'target', 1),
    'mode': string(plan, 'mode', 'check'),
    'actual': 0,
    ...patch,
  });
}

Future<void> openCheck(
  BuildContext context,
  Planner planner,
  Record task,
  DateTime day,
) => showDialog<void>(
  context: context,
  builder: (_) => CheckDetail(planner, task, day),
);

class CheckDetail extends StatefulWidget {
  const CheckDetail(this.planner, this.task, this.day, {super.key});
  final Planner planner;
  final Record task;
  final DateTime day;
  @override
  State<CheckDetail> createState() => _CheckDetailState();
}

class _CheckDetailState extends State<CheckDetail> {
  late final Timer clock;
  final amount = TextEditingController();
  bool saving = false;
  String error = '';

  @override
  void initState() {
    super.initState();
    final row = checkOn(widget.planner, widget.task, widget.day);
    final plan = taskPlan(widget.planner, widget.task, widget.day);
    final mode = string(row?.data ?? plan, 'mode', 'check');
    amount.text =
        '${number(row?.data ?? {}, 'actual') ~/ (mode == 'duration' ? 60 : 1)}';
    clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> save(Json patch, {bool close = false}) async {
    setState(() {
      saving = true;
      error = '';
    });
    try {
      await saveCheck(widget.planner, widget.task, widget.day, patch);
      if (close && mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => error = 'Falha ao salvar.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  void dispose() {
    clock.cancel();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final planner = widget.planner;
    final row = checkOn(planner, widget.task, widget.day);
    final plan = taskPlan(planner, widget.task, widget.day);
    final data = row?.data ?? {};
    final mode = string(data, 'mode', string(plan, 'mode', 'check'));
    final target = number(data, 'target', number(plan, 'target', 1));
    final seconds = timerSeconds(data);
    final running = string(data, 'timerStarted').isNotEmpty;
    final eligible =
        dueTask(planner, widget.task, widget.day) ||
        string(plan, 'frequency') == 'quota' && !flag(plan, 'paused') ||
        row != null;
    return AlertDialog(
      title: Text(row?.title ?? widget.task.title),
      content: SizedBox(
        width: 390,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${DateFormatDay.of(widget.day)} · ${row?.xp ?? 0} XP'),
              const SizedBox(height: 14),
              if (!eligible)
                const Text('Nenhuma ocorrência prevista nesta data.'),
              if (eligible && mode == 'duration') ...[
                Text(
                  '${seconds ~/ 3600}:${(seconds ~/ 60 % 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                Wrap(
                  spacing: 7,
                  children: [
                    OutlinedButton.icon(
                      onPressed: saving
                          ? null
                          : () => save(
                              running
                                  ? {
                                      'timerStarted': '',
                                      'timerSeconds': seconds,
                                    }
                                  : {
                                      'timerStarted': DateTime.now()
                                          .toUtc()
                                          .toIso8601String(),
                                    },
                            ),
                      icon: Icon(running ? Icons.pause : Icons.play_arrow),
                      label: Text(running ? 'Pausar' : 'Iniciar'),
                    ),
                    OutlinedButton(
                      onPressed: saving
                          ? null
                          : () => save({
                              'actual': seconds,
                              'timerStarted': '',
                              'timerSeconds': seconds,
                            }, close: true),
                      child: const Text('Registrar tempo'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              if (eligible && mode != 'check')
                textField(
                  amount,
                  mode == 'duration'
                      ? 'Minutos registrados (meta ${target ~/ 60})'
                      : 'Quantidade (meta $target)',
                  type: TextInputType.number,
                ),
              if (error.isNotEmpty) Text(error),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Fechar'),
        ),
        if (eligible && number(data, 'actual') > 0)
          TextButton(
            onPressed: saving ? null : () => save({'actual': 0}, close: true),
            child: const Text('Desfazer'),
          ),
        if (eligible)
          FilledButton(
            onPressed: saving
                ? null
                : () {
                    final value = mode == 'check'
                        ? target
                        : int.tryParse(amount.text.trim()) ?? -1;
                    if (value < 0 || value > 1000000) {
                      setState(
                        () => error = 'Digite um número entre 0 e 1.000.000.',
                      );
                    } else {
                      save({
                        'actual': value * (mode == 'duration' ? 60 : 1),
                      }, close: true);
                    }
                  },
            child: Text(mode == 'check' ? 'Concluir' : 'Salvar progresso'),
          ),
      ],
    );
  }
}
