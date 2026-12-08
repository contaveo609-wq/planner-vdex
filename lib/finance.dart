import 'package:material_ui/material_ui.dart';

import 'domain.dart';
import 'organize.dart' show MonthControls;
import 'planner.dart';
import 'widgets.dart';

class Movement {
  const Movement(this.series, this.day, this.data, this.override);
  final Record series;
  final DateTime day;
  final Json data;
  final Record? override;
  int get cents =>
      number(data, 'cents') * (string(data, 'direction') == 'income' ? 1 : -1);
}

String movementId(Record series, DateTime day) =>
    idFor('finance/${series.id}/${dateKey(day)}');

Iterable<Movement> movementsOn(Planner planner, DateTime day) sync* {
  for (final series in planner.kind('finance')) {
    final schedule = scheduleOn(series, day);
    final override = planner.byId(movementId(series, day));
    if (flag(override?.data ?? {}, 'cancelled')) continue;
    if (override != null || financeDue(schedule, day)) {
      yield Movement(series, day, {...schedule, ...?override?.data}, override);
    }
  }
}

class FinancePage extends StatefulWidget {
  const FinancePage(this.planner, {super.key});
  final Planner planner;
  @override
  State<FinancePage> createState() => _FinancePageState();
}

class _FinancePageState extends State<FinancePage> {
  DateTime? selected;
  String period = 'monthly';

  @override
  Widget build(BuildContext context) {
    final planner = widget.planner;
    final day = selected ?? planner.today;
    final start = period == 'once' ? day : cycleStart(day, period);
    final end = period == 'once' ? day : cycleEnd(day, period);
    final list = <Movement>[
      for (var i = 0; i <= end.difference(start).inDays; i++)
        ...movementsOn(planner, plusDays(start, i)),
    ].reversed.toList();
    final income = list
        .where((row) => row.cents > 0)
        .fold(0, (sum, row) => sum + row.cents);
    final expense = list
        .where((row) => row.cents < 0)
        .fold(0, (sum, row) => sum - row.cents);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          'Finanças',
          action: addButton(
            'Novo lançamento',
            () => editFinance(context, planner, day),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final entry in const {
              'once': 'Dia',
              'weekly': 'Semana',
              'monthly': 'Mês',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: period == entry.key,
                onSelected: (_) => setState(() => period = entry.key),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MonthControls(
                day,
                (delta) => setState(
                  () => selected = period == 'monthly'
                      ? DateTime.utc(day.year, day.month + delta)
                      : plusDays(day, delta * (period == 'weekly' ? 7 : 1)),
                ),
                label: period == 'monthly'
                    ? monthLabel(day)
                    : '${shortDate(start)}–${shortDate(end)}',
              ),
              Wrap(
                spacing: 32,
                runSpacing: 12,
                children: [
                  financeTotal(context, 'Saldo', income - expense),
                  financeTotal(context, 'Receitas', income),
                  financeTotal(context, 'Despesas', expense),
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
              const Section('Lançamentos'),
              if (list.isEmpty) const Empty('Nenhum lançamento no período.'),
              for (final move in list)
                RecordTile(
                  string(move.data, 'title'),
                  subtitle:
                      '${shortDate(move.day)} · ${periods[string(move.data, 'frequency')] ?? 'Ocorrência'}',
                  leading: Icon(
                    move.cents >= 0 ? Icons.south_west : Icons.north_east,
                  ),
                  trailing: Text(currency(move.cents)),
                  onTap: () => financeOptions(context, planner, move),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

Widget financeTotal(BuildContext context, String title, int cents) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(title),
    Text(currency(cents), style: Theme.of(context).textTheme.titleLarge),
  ],
);

Future<void> financeOptions(
  BuildContext context,
  Planner planner,
  Movement move,
) async {
  final recurring =
      string(scheduleOn(move.series, move.day), 'frequency') != 'once';
  final option = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(string(move.data, 'title')),
      content: Text('${DateFormatDay.of(move.day)} · ${currency(move.cents)}'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Voltar'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, 'cancel'),
          child: const Text('Excluir ocorrência'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, 'occurrence'),
          child: const Text('Editar ocorrência'),
        ),
        if (recurring)
          FilledButton(
            onPressed: () => Navigator.pop(context, 'future'),
            child: const Text('Editar futuras'),
          ),
      ],
    ),
  );
  if (!context.mounted || option == null) return;
  if (option == 'cancel') {
    if (!await confirm(
      context,
      'Excluir lançamento?',
      'A exclusão vale para esta data.',
      'Excluir',
    )) {
      return;
    }
    await planner.save('financeEntry', movementId(move.series, move.day), {
      'financeId': move.series.id,
      'date': dateKey(move.day),
      'cancelled': true,
    });
    return;
  }
  await editFinance(
    context,
    planner,
    move.day,
    move: move,
    single: option == 'occurrence',
  );
}

Future<void> editFinance(
  BuildContext context,
  Planner planner,
  DateTime day, {
  Movement? move,
  bool single = false,
}) async {
  final data = move?.data ?? {};
  final amount = number(data, 'cents');
  final initial = amount == 0
      ? ''
      : '${amount ~/ 100},${(amount % 100).toString().padLeft(2, '0')}';
  final anchor = move != null && !single
      ? DateTime.tryParse(string(scheduleOn(move.series, day), 'anchor')) ?? day
      : day;
  await Editor.open<void>(
    context,
    single ? 'Editar ocorrência' : 'Lançamento',
    (editor) => [
      editor.input(
        'title',
        'Descrição',
        initial: string(data, 'title'),
        required: true,
      ),
      editor.select(
        'direction',
        'Tipo',
        string(data, 'direction', 'expense'),
        const {'income': 'Receita', 'expense': 'Despesa'},
      ),
      editor.input(
        'value',
        'Valor em reais',
        initial: initial,
        required: true,
        type: const TextInputType.numberWithOptions(decimal: true),
        validate: (text) =>
            (parseCents(text) ?? 0) > 0 ? null : 'Digite um valor, como 49,90.',
      ),
      if (!single) ...[
        editor.date('anchor', 'Data base', anchor),
        editor.select(
          'frequency',
          'Recorrência',
          string(data, 'frequency', 'once'),
          periods,
        ),
        if (move != null) ...[
          Text('Vale a partir de ${DateFormatDay.of(day)}.'),
          editor.toggle('paused', 'Interromper próximas ocorrências', false),
        ],
      ],
    ],
    (editor) async {
      final patch = {
        'title': editor.text('title'),
        'cents': parseCents(editor.text('value')),
        'direction': editor.value('direction', 'expense'),
      };
      if (single && move != null) {
        await planner.save('financeEntry', movementId(move.series, day), {
          ...patch,
          'financeId': move.series.id,
          'date': dateKey(day),
          'cancelled': false,
        });
      } else {
        final date = editor.value('anchor', anchor);
        final newSchedule = {
          ...patch,
          'anchor': dateKey(date),
          'from': dateKey(move == null ? date : day),
          'frequency': editor.value('frequency', 'once'),
          'paused': editor.value('paused', false),
        };
        await planner.save('finance', move?.series.id ?? uuid.v4(), {
          'schedules': replaceSchedule(move?.series, newSchedule),
        });
      }
      if (editor.mounted) editor.close();
    },
  );
}
