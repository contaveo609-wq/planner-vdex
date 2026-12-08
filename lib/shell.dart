import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:timezone/timezone.dart' as tz;

import 'activity.dart';
import 'calendar.dart';
import 'checklist.dart';
import 'domain.dart';
import 'finance.dart';
import 'organize.dart';
import 'planner.dart';
import 'widgets.dart';

class Destination {
  const Destination(this.key, this.title, this.icon);
  final String key;
  final String title;
  final IconData icon;
}

const primaryPages = [
  Destination('home', 'Painel', Icons.space_dashboard_outlined),
  Destination('check', 'Checklist', Icons.checklist_rounded),
  Destination('goals', 'Metas', Icons.flag_outlined),
  Destination('calendar', 'Calendário', Icons.calendar_month_outlined),
];

const modulePages = [
  Destination('routine', 'Rotina', Icons.view_week_outlined),
  Destination('journal', 'Diário', Icons.auto_stories_outlined),
  Destination('training', 'Treinos', Icons.fitness_center_outlined),
  Destination('challenges', 'Desafios', Icons.bolt_outlined),
  Destination('finance', 'Finanças', Icons.account_balance_wallet_outlined),
  Destination('habit', 'Hábitos a reduzir', Icons.spa_outlined),
  Destination('pause', 'Pausa guiada', Icons.self_improvement),
  Destination('profiles', 'Perfis pessoais', Icons.person_outline),
  Destination('awards', 'Conquistas', Icons.workspace_premium_outlined),
  Destination('settings', 'Conta e preferências', Icons.settings_outlined),
];

bool enabled(Planner planner, String key) => switch (key) {
  'journal' => planner.preferences[key] != false,
  'habit' || 'pause' || 'profiles' => flag(planner.preferences, key),
  _ => true,
};

class PlannerShell extends StatefulWidget {
  const PlannerShell({
    required this.planner,
    required this.signOut,
    required this.reconnect,
    required this.reauthorize,
    super.key,
  });
  final Planner planner;
  final Future<void> Function() signOut;
  final Future<void> Function() reconnect;
  final Future<void> Function(String, String) reauthorize;
  @override
  State<PlannerShell> createState() => _PlannerShellState();
}

class _PlannerShellState extends State<PlannerShell> {
  String page = 'home';
  late int lastXp;
  late Timer calendarClock;
  late DateTime lastDay;

  @override
  void initState() {
    super.initState();
    lastXp = widget.planner.xp;
    lastDay = widget.planner.today;
    widget.planner.addListener(pointsChanged);
    calendarClock = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && widget.planner.today != lastDay) {
        setState(() => lastDay = widget.planner.today);
      }
    });
  }

  void pointsChanged() {
    final planner = widget.planner;
    if (planner.xp > lastXp && flag(planner.preferences, 'sound')) {
      unawaited(SystemSound.play(SystemSoundType.click));
    }
    lastXp = planner.xp;
  }

  @override
  void dispose() {
    calendarClock.cancel();
    widget.planner.removeListener(pointsChanged);
    super.dispose();
  }

  void navigate(String next) => setState(() => page = next);

  @override
  Widget build(BuildContext context) {
    final planner = widget.planner;
    return ListenableBuilder(
      listenable: planner,
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          final desktop = constraints.maxWidth >= 920;
          final modules = modulePages
              .where((item) => enabled(planner, item.key))
              .toList();
          final topIndex = primaryPages.indexWhere((item) => item.key == page);
          final navIndex = topIndex < 0 ? 4 : topIndex;
          final destination = switch (page) {
            'check' => ChecklistPage(planner),
            'goals' => GoalsPage(planner),
            'calendar' => CalendarPage(planner),
            'routine' => RoutinePage(planner),
            'journal' => JournalPage(planner),
            'training' => WorkoutPage(planner),
            'challenges' => ChallengePage(planner),
            'finance' => FinancePage(planner),
            'habit' => HabitsPage(planner),
            'pause' => PausePage(planner),
            'profiles' => ProfilesPage(planner),
            'awards' => AwardsPage(planner),
            'settings' => PreferencesPage(
              planner,
              widget.signOut,
              widget.reauthorize,
            ),
            'more' => MorePage(modules, navigate),
            _ => Dashboard(planner, navigate),
          };

          return Scaffold(
            appBar: desktop
                ? null
                : AppBar(
                    title: const Brand(dark: false),
                    actions: [
                      if (enabled(planner, 'pause'))
                        IconButton(
                          tooltip: 'Pausa guiada',
                          onPressed: () => navigate('pause'),
                          icon: const Icon(Icons.self_improvement),
                        ),
                      IconButton(
                        tooltip: planner.syncLabel,
                        onPressed: () => navigate('settings'),
                        icon: Icon(
                          planner.conflicts.isNotEmpty
                              ? Icons.sync_problem_outlined
                              : Icons.cloud_outlined,
                        ),
                      ),
                    ],
                  ),
            bottomNavigationBar: desktop
                ? null
                : NavigationBar(
                    selectedIndex: navIndex,
                    onDestinationSelected: (index) =>
                        navigate(index == 4 ? 'more' : primaryPages[index].key),
                    destinations: [
                      for (final item in primaryPages)
                        NavigationDestination(
                          icon: Icon(item.icon),
                          label: item.title,
                        ),
                      const NavigationDestination(
                        icon: Icon(Icons.more_horiz),
                        label: 'Mais',
                      ),
                    ],
                  ),
            body: SafeArea(
              top: desktop,
              child: Row(
                children: [
                  if (desktop)
                    Sidebar(
                      [...primaryPages, ...modules],
                      page,
                      navigate,
                      planner,
                    ),
                  Expanded(
                    child: Column(
                      children: [
                        if (desktop)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(30, 18, 30, 2),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (planner.offlineDemo)
                                  const Text('Dados de exemplo'),
                                const SizedBox(width: 12),
                                TextButton.icon(
                                  onPressed: planner.conflicts.isNotEmpty
                                      ? () => navigate('settings')
                                      : widget.reconnect,
                                  icon: Icon(
                                    planner.conflicts.isNotEmpty
                                        ? Icons.sync_problem_outlined
                                        : Icons.cloud_outlined,
                                    size: 17,
                                  ),
                                  label: Text(planner.syncLabel),
                                ),
                              ],
                            ),
                          ),
                        Expanded(
                          child: SingleChildScrollView(
                            key: PageStorageKey(page),
                            padding: EdgeInsets.fromLTRB(
                              desktop ? 34 : 16,
                              desktop ? 15 : 11,
                              desktop ? 34 : 16,
                              30,
                            ),
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 1340,
                                ),
                                child: KeyedSubtree(
                                  key: ValueKey(page),
                                  child: destination,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class Sidebar extends StatelessWidget {
  const Sidebar(
    this.items,
    this.current,
    this.select,
    this.planner, {
    super.key,
  });
  final List<Destination> items;
  final String current;
  final ValueChanged<String> select;
  final Planner planner;

  @override
  Widget build(BuildContext context) => Container(
    width: 222,
    color: ink,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(21, 26, 15, 25),
          child: Brand(),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [
              for (var index = 0; index < items.length; index++) ...[
                if (index == primaryPages.length)
                  Divider(
                    color: Colors.white.withValues(alpha: .16),
                    height: 24,
                  ),
                _sidebarItem(items[index]),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(21, 13, 14, 20),
          child: Text(
            'Ciclo ${planner.cycle}  ·  Nível ${levelFor(planner.xp)}',
            style: const TextStyle(color: Color(0xffd0d1e4), fontSize: 13),
          ),
        ),
      ],
    ),
  );

  Widget _sidebarItem(Destination item) {
    final active = item.key == current;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: active ? const Color(0xff353b67) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: ListTile(
          dense: true,
          visualDensity: const VisualDensity(vertical: -1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          selected: active,
          leading: Icon(
            item.icon,
            color: active ? lime : const Color(0xffb5b8d5),
            size: 20,
          ),
          title: Text(
            item.title,
            style: TextStyle(
              color: active ? Colors.white : const Color(0xffdedfed),
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          onTap: () => select(item.key),
        ),
      ),
    );
  }
}

class MorePage extends StatelessWidget {
  const MorePage(this.modules, this.navigate, {super.key});
  final List<Destination> modules;
  final ValueChanged<String> navigate;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const PageHeading('Mais'),
      Panel(
        child: Column(
          children: [
            for (final item in modules)
              RecordTile(
                item.title,
                leading: Icon(item.icon),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => navigate(item.key),
              ),
          ],
        ),
      ),
    ],
  );
}

class Dashboard extends StatelessWidget {
  const Dashboard(this.planner, this.navigate, {super.key});
  final Planner planner;
  final ValueChanged<String> navigate;

  @override
  Widget build(BuildContext context) {
    final day = planner.today;
    final tasks = planner
        .kind('task')
        .where((task) => dueTask(planner, task, day))
        .toList();
    final next = [...tasks]
      ..sort(
        (a, b) =>
            checked(a, day).toString().compareTo(checked(b, day).toString()),
      );
    final done = tasks.where((task) => checked(task, day)).length;
    final ratio = tasks.isEmpty ? 0.0 : done / tasks.length;
    final blocks = routineBlocks(planner, day);
    final goals =
        planner.kind('goal').where((goal) {
          final due = goalDeadline(goal, day);
          return !due.isBefore(day) &&
              due.difference(day).inDays <= 30 &&
              !flag(planner.byId(goalRunId(goal, day))?.data ?? {}, 'done');
        }).toList()..sort(
          (a, b) => goalDeadline(a, day).compareTo(goalDeadline(b, day)),
        );

    final actions = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Section(
            'Próximas ações',
            action: TextButton(
              onPressed: () => navigate('check'),
              child: const Text('Ver checklist'),
            ),
          ),
          if (tasks.isEmpty)
            Empty(
              'Nenhuma tarefa prevista para hoje.',
              icon: Icons.checklist_rounded,
            ),
          for (final task in next.take(5)) CheckTile(planner, task, day),
          if (tasks.isEmpty)
            TextButton.icon(
              onPressed: () => editTask(context, planner, day),
              icon: const Icon(Icons.add),
              label: const Text('Criar tarefa'),
            ),
        ],
      ),
    );
    final routine = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Section(
            'Rotina de hoje',
            action: IconButton(
              onPressed: () => navigate('routine'),
              icon: const Icon(Icons.arrow_forward),
              tooltip: 'Abrir rotina',
            ),
          ),
          if (blocks.isEmpty)
            const Empty('Nenhum bloco planejado.', icon: Icons.schedule),
          for (final block in blocks.take(4))
            RecordTile(
              block.title,
              subtitle: string(block.data, 'category'),
              leading: Text(
                string(block.data, 'start'),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              onTap: () => editRoutine(context, planner, day, row: block),
            ),
        ],
      ),
    );
    final deadlines = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Section(
            'Metas próximas',
            action: IconButton(
              onPressed: () => navigate('goals'),
              icon: const Icon(Icons.arrow_forward),
              tooltip: 'Abrir metas',
            ),
          ),
          if (goals.isEmpty)
            const Empty(
              'Nenhuma meta com prazo nos próximos 30 dias.',
              icon: Icons.flag_outlined,
            ),
          for (final goal in goals.take(3)) GoalTile(planner, goal),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          'Hoje',
          subtitle: longDate(day),
          action: addButton(
            'Nova tarefa',
            () => editTask(context, planner, day),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final desktop = constraints.maxWidth >= 745;
            final hero = ProgressHero(
              planner,
              done,
              tasks.length,
              ratio,
              () => navigate('awards'),
            );
            if (!desktop) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  hero,
                  const SizedBox(height: 14),
                  actions,
                  const SizedBox(height: 14),
                  routine,
                  const SizedBox(height: 14),
                  deadlines,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 6,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [hero, const SizedBox(height: 16), routine],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [actions, const SizedBox(height: 16), deadlines],
                  ),
                ),
              ],
            );
          },
        ),
        if (enabled(planner, 'pause'))
          Padding(
            padding: const EdgeInsets.only(top: 13),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => navigate('pause'),
                icon: const Icon(Icons.self_improvement),
                label: const Text('Pausa guiada'),
              ),
            ),
          ),
      ],
    );
  }

  bool checked(Record task, DateTime day) {
    final row = checkOn(planner, task, day);
    return row != null &&
        number(row.data, 'actual') >= number(row.data, 'target', 1);
  }
}

class ProgressHero extends StatelessWidget {
  const ProgressHero(
    this.planner,
    this.done,
    this.total,
    this.ratio,
    this.open, {
    super.key,
  });
  final Planner planner;
  final int done;
  final int total;
  final double ratio;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final xp = planner.xp;
    final level = levelFor(xp);
    final remaining = level == 30 ? 0 : level * 100 - xp;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Material(
        color: navy,
        child: InkWell(
          onTap: open,
          child: Stack(
            children: [
              const Positioned.fill(
                child: CustomPaint(painter: OrbitsPainter()),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(23, 23, 23, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Progresso do dia',
                      style: TextStyle(
                        color: Color(0xffe2e2f4),
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      '${(ratio * 100).round()}%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 52,
                        letterSpacing: -2.5,
                        height: 1.1,
                      ),
                    ),
                    Text(
                      '$done de $total tarefas',
                      style: const TextStyle(color: Color(0xffd0d1eb)),
                    ),
                    const SizedBox(height: 19),
                    Divider(color: Colors.white.withValues(alpha: .18)),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: lime,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Nível $level',
                            style: const TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            '$xp XP no ciclo',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                        const Icon(
                          Icons.arrow_forward,
                          color: Color(0xffcacceb),
                          size: 19,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(8),
                      value: level == 30 ? 1 : (xp % 100) / 100,
                      color: lime,
                      backgroundColor: Colors.white.withValues(alpha: .17),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      level == 30
                          ? 'Nível máximo do ciclo'
                          : '$remaining XP para o próximo nível',
                      style: const TextStyle(
                        color: Color(0xffd0d1eb),
                        fontSize: 12,
                      ),
                    ),
                    if (!planner.offlineDemo && planner.pending)
                      Text(
                        '${planner.confirmedXp} XP confirmados',
                        style: const TextStyle(
                          color: Color(0xffd0d1eb),
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class OrbitsPainter extends CustomPainter {
  const OrbitsPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width - 71, 43);
    final paint = Paint()
      ..color = const Color(0xff575199).withValues(alpha: .54)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-.34);
    for (var step = 1; step <= 5; step++) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: 50 + step * 48,
          height: 25 + step * 27,
        ),
        paint,
      );
    }
    canvas.restore();
    canvas.drawCircle(center + const Offset(-24, 43), 5, Paint()..color = lime);
    canvas.drawCircle(
      center + const Offset(21, -8),
      3,
      Paint()..color = const Color(0xffb6a7fb),
    );
    canvas.drawCircle(
      center + const Offset(-75, -17),
      2,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(OrbitsPainter oldDelegate) => false;
}

class PreferencesPage extends StatelessWidget {
  const PreferencesPage(
    this.planner,
    this.signOut,
    this.reauthorize, {
    super.key,
  });
  final Planner planner;
  final Future<void> Function() signOut;
  final Future<void> Function(String, String) reauthorize;

  @override
  Widget build(BuildContext context) {
    final prefs = planner.preferences;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeading('Conta e preferências'),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Section(planner.offlineDemo ? 'Modo de exemplo' : 'Conta'),
              if (planner.offlineDemo)
                const Text(
                  'A conta de exemplo guarda dados só neste dispositivo.',
                )
              else ...[
                Text(planner.syncLabel),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    TextButton.icon(
                      onPressed: planner.syncing ? null : planner.sync,
                      icon: const Icon(Icons.sync),
                      label: const Text('Sincronizar'),
                    ),
                    TextButton(
                      onPressed: planner.syncing
                          ? null
                          : () async {
                              try {
                                await planner.reload();
                              } catch (_) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Falha ao recarregar. A fila foi preservada.',
                                      ),
                                    ),
                                  );
                                }
                              }
                            },
                      child: const Text('Recarregar da nuvem'),
                    ),
                    TextButton(
                      onPressed: () => Editor.open<void>(
                        context,
                        'Reautenticar',
                        (editor) => [
                          editor.input(
                            'email',
                            'E-mail',
                            required: true,
                            type: TextInputType.emailAddress,
                          ),
                          editor.input(
                            'password',
                            'Senha',
                            required: true,
                            secret: true,
                          ),
                        ],
                        (editor) async {
                          await reauthorize(
                            editor.text('email'),
                            editor.text('password'),
                          );
                          if (editor.mounted) editor.close();
                        },
                      ),
                      child: const Text('Reautenticar'),
                    ),
                  ],
                ),
              ],
              if (planner.conflicts.isNotEmpty)
                FilledButton(
                  onPressed: () => conflictsDialog(context, planner),
                  child: const Text('Resolver conflitos'),
                ),
              for (final row in planner.kind('recovered'))
                RecordTile(
                  'Edição recuperada',
                  subtitle:
                      '${string(row.data, 'kind')} · ${string(jsonMap(row.data['original']), 'title')}',
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Edição recuperada'),
                      content: SizedBox(
                        width: 440,
                        child: SingleChildScrollView(
                          child: SelectableText(
                            printFields(jsonMap(row.data['original'])),
                          ),
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Fechar'),
                        ),
                      ],
                    ),
                  ),
                ),
              TextButton.icon(
                icon: const Icon(Icons.logout),
                label: const Text('Sair ou trocar de conta'),
                onPressed: () async {
                  if (await confirm(
                    context,
                    'Sair da conta?',
                    planner.pending
                        ? 'As alterações pendentes ficam guardadas para esta conta. Elas voltam quando você entrar novamente.'
                        : 'Você pode entrar com a mesma conta em outro dispositivo.',
                    'Sair',
                  )) {
                    await signOut();
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Section(
                'Aparência e fuso',
                action: TextButton(
                  onPressed: () => tour(context),
                  child: const Text('Abrir tour'),
                ),
              ),
              RecordTile(
                'Fuso horário',
                subtitle: string(prefs, 'zone', 'America/Sao_Paulo'),
                leading: const Icon(Icons.language),
                onTap: () => timezoneDialog(context, planner),
              ),
              DropdownButtonFormField<String>(
                initialValue: string(prefs, 'appearance', 'system'),
                decoration: const InputDecoration(labelText: 'Tema'),
                items: const [
                  DropdownMenuItem(value: 'system', child: Text('Sistema')),
                  DropdownMenuItem(value: 'light', child: Text('Claro')),
                  DropdownMenuItem(value: 'dark', child: Text('Escuro')),
                ],
                onChanged: (value) => planner.save(
                  'preferences',
                  Planner.prefsId,
                  {'appearance': value},
                ),
              ),
              preferenceSwitch('sound', 'Sons de progresso'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('Módulos opcionais'),
              preferenceSwitch('journal', 'Diário', fallback: true),
              preferenceSwitch('habit', 'Hábitos a reduzir'),
              preferenceSwitch('pause', 'Pausa guiada'),
              preferenceSwitch('profiles', 'Perfis pessoais'),
            ],
          ),
        ),
      ],
    );
  }

  Widget preferenceSwitch(String key, String label, {bool fallback = false}) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        value: planner.preferences[key] as bool? ?? fallback,
        onChanged: (value) =>
            planner.save('preferences', Planner.prefsId, {key: value}),
      );
}

Future<void> timezoneDialog(BuildContext context, Planner planner) async {
  final zones = tz.timeZoneDatabase.locations.keys.toList()..sort();
  await Editor.open<void>(
    context,
    'Fuso horário',
    (editor) => [
      editor.input(
        'zone',
        'Identificador IANA',
        initial: string(planner.preferences, 'zone', 'America/Sao_Paulo'),
        required: true,
        validate: (value) => zones.contains(value)
            ? null
            : 'Use um fuso válido, como America/Recife.',
      ),
      const Text(
        'Exemplos: America/Sao_Paulo, America/Manaus, Europe/Lisbon e UTC.',
      ),
    ],
    (editor) async {
      await planner.save('preferences', Planner.prefsId, {
        'zone': editor.text('zone'),
      });
      if (editor.mounted) editor.close();
    },
  );
}

String printFields(Json fields) => fields.entries
    .where((entry) => entry.key != 'imageUpload')
    .map((entry) => '${entry.key} · ${entry.value}')
    .join('\n');

Future<void> conflictsDialog(BuildContext context, Planner planner) async {
  await Editor.open<void>(
    context,
    'Resolver alterações',
    (editor) => [
      for (final conflict in planner.conflicts) ...[
        Text(
          string(jsonMap(conflict['local']), 'title', 'Registro alterado'),
          style: Theme.of(editor.context).textTheme.titleMedium,
        ),
        if (flag(conflict, 'deleted'))
          const Text('O registro foi excluído em outro aparelho.'),
        ExpansionTile(
          title: const Text('Ver minha edição e a versão da nuvem'),
          children: [
            SelectableText(
              'Minha edição\n${printFields(jsonMap(conflict['local']))}',
            ),
            const Divider(),
            SelectableText('Nuvem\n${printFields(jsonMap(conflict['cloud']))}'),
          ],
        ),
        editor.select(string(conflict, 'id'), 'Manter', false, {
          false: 'Versão da nuvem',
          true: flag(conflict, 'deleted')
              ? 'Guardar edição recuperável'
              : 'Minha edição',
        }),
      ],
    ],
    (editor) async {
      await planner.resolve({
        for (final issue in planner.conflicts)
          string(issue, 'id'): editor.value(string(issue, 'id'), false),
      });
      if (editor.mounted) editor.close();
    },
  );
}

Future<void> tour(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Conheça a Órbita'),
    content: const Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '1. Crie uma tarefa no Checklist. Escolha dias, quantidade ou duração.',
        ),
        SizedBox(height: 10),
        Text(
          '2. Registre o progresso. O Painel mostra tarefas concluídas e XP do ciclo.',
        ),
        SizedBox(height: 10),
        Text('3. Abra o Calendário para rever registros, prazos e a rotina.'),
        SizedBox(height: 10),
        Text(
          '4. Use sua conta nos dois aparelhos. As mudanças feitas offline entram na fila de sincronização.',
        ),
      ],
    ),
    actions: [
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Concluir'),
      ),
    ],
  ),
);

class AwardsPage extends StatelessWidget {
  const AwardsPage(this.planner, {super.key});
  final Planner planner;
  @override
  Widget build(BuildContext context) {
    final level = levelFor(planner.xp);
    final history = planner.kind('prestige').toList();
    final available =
        level == 30 &&
        (planner.offlineDemo ||
            (!planner.pending &&
                planner.contacted &&
                !planner.syncFailed &&
                planner.confirmedXp >= 2900));
    final awards = milestones(planner.records);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          'Conquistas',
          subtitle: 'Ciclo ${planner.cycle} · Nível $level',
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('Marcos'),
              for (final (key, title, count, target) in awards)
                RecordTile(
                  title,
                  leading: Icon(
                    count >= target ||
                            planner.byId(idFor('achievement/$key')) != null
                        ? Icons.workspace_premium
                        : Icons.lock_outline,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  subtitle:
                      count >= target ||
                          planner.byId(idFor('achievement/$key')) != null
                      ? 'Conquistado'
                      : '${math.min(count, target)} de $target',
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('Prestígio'),
              Text(
                available
                    ? 'Você chegou ao nível 30.'
                    : 'Disponível após confirmar o nível 30.',
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: !available
                    ? null
                    : () async {
                        if (!await confirm(
                          context,
                          'Iniciar novo ciclo?',
                          'O nível do ciclo volta a 1. Seu histórico e conquistas são preservados.',
                          'Confirmar prestígio',
                        )) {
                          return;
                        }
                        final cycle = planner.cycle;
                        if (!planner.offlineDemo &&
                            (planner.pending || planner.confirmedXp < 2900)) {
                          return;
                        }
                        await planner.save(
                          'prestige',
                          idFor('prestige/$cycle'),
                          {
                            'title': 'Prestígio',
                            'cycle': cycle,
                            'date': dateKey(planner.today),
                          },
                        );
                      },
                child: const Text('Confirmar prestígio'),
              ),
              for (final item in history)
                RecordTile(
                  'Ciclo ${number(item.data, 'cycle')} concluído',
                  subtitle: DateFormatDay.of(
                    civilParse(string(item.data, 'date')),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
