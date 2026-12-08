import 'package:material_ui/material_ui.dart';

import 'activity.dart';
import 'checklist.dart';
import 'domain.dart';
import 'finance.dart';
import 'organize.dart';
import 'planner.dart';
import 'widgets.dart';

class CalendarEvent {
  const CalendarEvent(
    this.title,
    this.caption,
    this.icon,
    this.done,
    this.open,
  );
  final String title;
  final String caption;
  final IconData icon;
  final bool done;
  final VoidCallback open;
}

class CalendarPage extends StatefulWidget {
  const CalendarPage(this.planner, {super.key});
  final Planner planner;
  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  DateTime? selected;
  DateTime? month;
  String mode = 'month';
  bool finance = false;

  @override
  Widget build(BuildContext context) {
    final planner = widget.planner;
    final day = selected ?? planner.today;
    final shown = month ?? day;
    final week = weekStart(day);
    final colors = Theme.of(context).colorScheme;
    final events = eventsOn(context, planner, day, finance: finance);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeading('Calendário'),
        Wrap(
          spacing: 8,
          runSpacing: 7,
          children: [
            for (final entry in const {
              'month': 'Mês',
              'week': 'Semana',
              'day': 'Dia',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: entry.key == mode,
                onSelected: (_) => setState(() {
                  mode = entry.key;
                  month = day;
                }),
              ),
            FilterChip(
              label: const Text('Finanças'),
              selected: finance,
              onSelected: (value) => setState(() => finance = value),
            ),
            TextButton(
              onPressed: () => setState(() {
                selected = planner.today;
                month = planner.today;
              }),
              child: const Text('Hoje'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MonthControls(
                shown,
                (delta) => setState(() {
                  if (mode == 'month') {
                    month = DateTime.utc(shown.year, shown.month + delta);
                    selected = month;
                  } else {
                    selected = plusDays(day, delta * (mode == 'week' ? 7 : 1));
                  }
                }),
                label: mode == 'month'
                    ? null
                    : mode == 'day'
                    ? DateFormatDay.of(day)
                    : '${shortDate(week)}–${shortDate(plusDays(week, 6))}',
              ),
              if (mode == 'month')
                MonthGrid(
                  shown,
                  day,
                  (next) => setState(() {
                    selected = next;
                    month = next;
                  }),
                  dots: (date) {
                    final events = eventsOn(
                      context,
                      planner,
                      date,
                      finance: finance,
                    );
                    return {
                      for (final event in events)
                        event.done ? colors.primary : colors.outline,
                    }.toList();
                  },
                ),
              if (mode == 'week')
                Wrap(
                  spacing: 7,
                  children: [
                    for (var index = 0; index < 7; index++)
                      ChoiceChip(
                        label: Text(
                          '${weekdayLabels[index]} ${plusDays(week, index).day}',
                        ),
                        selected: day == plusDays(week, index),
                        onSelected: (_) =>
                            setState(() => selected = plusDays(week, index)),
                      ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Section(longDate(day)),
              if (events.isEmpty)
                const Empty(
                  'Nenhum evento para este dia.',
                  icon: Icons.event_available_outlined,
                ),
              for (final event in events)
                RecordTile(
                  event.title,
                  subtitle: event.caption,
                  leading: Icon(
                    event.icon,
                    color: event.done ? colors.primary : colors.outline,
                  ),
                  trailing: event.done
                      ? const Icon(Icons.check_circle_outline, size: 18)
                      : null,
                  onTap: event.open,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

List<CalendarEvent> eventsOn(
  BuildContext context,
  Planner planner,
  DateTime day, {
  required bool finance,
}) {
  final date = dateKey(day);
  final events = <CalendarEvent>[];
  for (final task in planner.kind('task')) {
    final row = checkOn(planner, task, day);
    final due = dueTask(planner, task, day);
    if (!due && row == null) continue;
    final done =
        row != null &&
        number(row.data, 'actual') >= number(row.data, 'target', 1);
    events.add(
      CalendarEvent(
        row?.title ?? task.title,
        done
            ? 'Checklist · concluído · ${row.xp} XP'
            : row != null && row.xp > 0
            ? 'Checklist · parcial · ${row.xp} XP'
            : 'Checklist · pendente',
        Icons.checklist,
        done,
        () => openCheck(context, planner, task, day),
      ),
    );
  }
  for (final goal in planner.kind('goal')) {
    if (date.compareTo(string(goal.data, 'start')) < 0 ||
        goalDeadline(goal, day) != day) {
      continue;
    }
    final done = flag(planner.byId(goalRunId(goal, day))?.data ?? {}, 'done');
    events.add(
      CalendarEvent(
        goal.title,
        done ? 'Meta finalizada' : 'Prazo da meta',
        Icons.flag_outlined,
        done,
        () => openGoal(context, planner, goal),
      ),
    );
  }
  for (final row in routineBlocks(planner, day)) {
    events.add(
      CalendarEvent(
        row.title,
        'Rotina planejada · ${string(row.data, 'start')}',
        Icons.schedule,
        false,
        () => editRoutine(context, planner, day, row: row),
      ),
    );
  }
  for (final row in routineActual(planner, day)) {
    events.add(
      CalendarEvent(
        row.title,
        'Rotina registrada · ${string(row.data, 'start')}',
        Icons.schedule,
        true,
        () => editRoutine(context, planner, day, row: row, actual: true),
      ),
    );
  }
  for (final row in planner.records.where(
    (row) => string(row.data, 'date') == date,
  )) {
    switch (row.kind) {
      case 'journal':
        if (planner.preferences['journal'] != false) {
          events.add(
            CalendarEvent(
              'Diário',
              '${moods[number(row.data, 'mood', 2)]} · ${row.xp} XP',
              Icons.book_outlined,
              true,
              () => editJournal(context, planner, day),
            ),
          );
        }
      case 'training':
        events.add(
          CalendarEvent(
            row.title,
            'Treino registrado · ${row.xp} XP',
            Icons.fitness_center_outlined,
            true,
            () =>
                workoutDetails(context, row, planner.kind('training').toList()),
          ),
        );
      case 'goalRun':
        final goal = planner.byId(string(row.data, 'goalId'));
        if (goal != null && flag(row.data, 'done')) {
          events.add(
            CalendarEvent(
              row.title,
              'Meta finalizada · ${row.xp} XP',
              Icons.flag_outlined,
              true,
              () => openGoal(context, planner, goal),
            ),
          );
        }
      case 'challenge':
        events.add(
          CalendarEvent(
            row.title,
            'Desafio iniciado · ${row.xp} XP',
            Icons.bolt,
            true,
            () => showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text(row.title),
                content: Text('Prazo · ${string(row.data, 'due')}'),
              ),
            ),
          ),
        );
      case 'prestige':
        events.add(
          CalendarEvent(
            'Prestígio',
            'Ciclo ${number(row.data, 'cycle')} concluído',
            Icons.workspace_premium_outlined,
            true,
            () => showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Prestígio'),
                content: Text('Ciclo ${number(row.data, 'cycle')} concluído'),
              ),
            ),
          ),
        );
    }
  }
  if (finance) {
    for (final movement in movementsOn(planner, day)) {
      events.add(
        CalendarEvent(
          string(movement.data, 'title'),
          currency(movement.cents),
          Icons.account_balance_wallet_outlined,
          !day.isAfter(planner.today),
          () => financeOptions(context, planner, movement),
        ),
      );
    }
  }
  return events;
}
