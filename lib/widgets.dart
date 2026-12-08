import 'package:material_ui/material_ui.dart';

import 'domain.dart';

const ink = Color(0xff151a35);
const navy = Color(0xff1c2143);
const violet = Color(0xff5947c1);
const lime = Color(0xffd9f882);

ThemeData orbitaTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors = ColorScheme.fromSeed(
    seedColor: violet,
    brightness: brightness,
    surface: dark ? const Color(0xff171929) : const Color(0xfff5f5fb),
    primary: dark ? const Color(0xffbbadff) : violet,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: colors);
  return base.copyWith(
    scaffoldBackgroundColor: colors.surface,
    textTheme: base.textTheme.copyWith(
      displaySmall: base.textTheme.displaySmall?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -1.4,
      ),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -.5,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.35),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLowest,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: colors.outlineVariant.withValues(alpha: .62),
    ),
  );
}

class Brand extends StatelessWidget {
  const Brand({this.dark = true, super.key});
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final primary = dark
        ? Colors.white
        : Theme.of(context).colorScheme.onSurface;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: lime,
            borderRadius: BorderRadius.circular(13),
          ),
          child: const Icon(Icons.public_rounded, color: ink, size: 23),
        ),
        const SizedBox(width: 11),
        Text(
          'Órbita',
          style: TextStyle(
            color: primary,
            fontSize: 24,
            fontWeight: FontWeight.w800,
            letterSpacing: -.75,
          ),
        ),
      ],
    );
  }
}

class Panel extends StatelessWidget {
  const Panel({
    required this.child,
    this.padding = const EdgeInsets.all(21),
    super.key,
  });
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .62)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: child,
    );
  }
}

class Section extends StatelessWidget {
  const Section(this.title, {this.action, super.key});
  final String title;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 13),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        ?action,
      ],
    ),
  );
}

class Empty extends StatelessWidget {
  const Empty(this.text, {this.icon = Icons.inbox_outlined, super.key});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 19),
    child: Row(
      children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

class PageHeading extends StatelessWidget {
  const PageHeading(this.title, {this.subtitle, this.action, super.key});
  final String title;
  final String? subtitle;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 14,
      spacing: 24,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: Theme.of(context).textTheme.displaySmall),
            if (subtitle != null) ...[
              const SizedBox(height: 5),
              Text(subtitle!),
            ],
          ],
        ),
        ?action,
      ],
    ),
  );
}

Widget textField(
  TextEditingController controller,
  String label, {
  bool required = false,
  bool secret = false,
  int lines = 1,
  TextInputType? type,
  String? Function(String)? validate,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: TextFormField(
    controller: controller,
    obscureText: secret,
    keyboardType: type,
    maxLines: lines,
    decoration: InputDecoration(labelText: label),
    validator: (value) {
      final input = value?.trim() ?? '';
      return required && input.isEmpty
          ? 'Preencha este campo.'
          : validate?.call(input);
    },
  ),
);

class Editor extends StatefulWidget {
  const Editor(this.title, this.body, this.onSave, {super.key});
  final String title;
  final List<Widget> Function(EditorState) body;
  final Future<void> Function(EditorState) onSave;

  static Future<T?> open<T>(
    BuildContext context,
    String title,
    List<Widget> Function(EditorState) body,
    Future<void> Function(EditorState) onSave,
  ) => showDialog<T>(
    context: context,
    builder: (_) => Editor(title, body, onSave),
  );

  @override
  State<Editor> createState() => EditorState();
}

class EditorState extends State<Editor> {
  final form = GlobalKey<FormState>();
  final controls = <String, TextEditingController>{};
  final values = <String, Object?>{};
  String error = '';
  bool saving = false;

  T value<T>(String key, T initial) =>
      values.putIfAbsent(key, () => initial) as T;
  void put(String key, Object? value) => setState(() => values[key] = value);
  String text(String key) => controls[key]?.text.trim() ?? '';
  int integer(String key, [int fallback = 0]) =>
      int.tryParse(text(key)) ?? fallback;

  Widget input(
    String key,
    String label, {
    String initial = '',
    bool required = false,
    int lines = 1,
    TextInputType? type,
    String? Function(String)? validate,
    bool secret = false,
  }) => textField(
    controls.putIfAbsent(key, () => TextEditingController(text: initial)),
    label,
    required: required,
    lines: lines,
    type: type,
    validate: validate,
    secret: secret,
  );

  Widget integerField(
    String key,
    String label,
    int initial, {
    int min = 0,
    int max = 9999999,
  }) => input(
    key,
    label,
    initial: '$initial',
    required: true,
    type: TextInputType.number,
    validate: (text) {
      final value = int.tryParse(text);
      return value != null && value >= min && value <= max
          ? null
          : 'Use um número de $min a $max.';
    },
  );

  Widget select<T>(
    String key,
    String label,
    T initial,
    Map<T, String> options,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: DropdownButtonFormField<T>(
      initialValue: value(key, initial),
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final item in options.entries)
          DropdownMenuItem(
            value: item.key,
            child: Text(item.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (chosen) => put(key, chosen),
    ),
  );

  Widget toggle(String key, String label, bool initial) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    value: value(key, initial),
    onChanged: (next) => put(key, next),
  );

  Widget date(String key, String label, DateTime initial) {
    final day = value(key, initial);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: OutlinedButton.icon(
        icon: const Icon(Icons.calendar_today_outlined),
        label: Text('$label · ${DateFormatDay.of(day)}'),
        onPressed: () async {
          final date = await showDatePicker(
            context: context,
            initialDate: day,
            firstDate: DateTime(1900),
            lastDate: DateTime(2200),
          );
          if (mounted && date != null) put(key, civil(date));
        },
      ),
    );
  }

  Widget time(String key, String label, String initial) {
    final value = this.value(key, initial);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: OutlinedButton.icon(
        icon: const Icon(Icons.schedule),
        label: Text('$label · $value'),
        onPressed: () async {
          final parts = value.split(':');
          final next = await showTimePicker(
            context: context,
            initialTime: TimeOfDay(
              hour: int.parse(parts.first),
              minute: int.parse(parts.last),
            ),
          );
          if (mounted && next != null) {
            put(
              key,
              '${next.hour.toString().padLeft(2, '0')}:${next.minute.toString().padLeft(2, '0')}',
            );
          }
        },
      ),
    );
  }

  void close<T>([T? result]) => Navigator.of(context).pop(result);

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = '';
    });
    try {
      await widget.onSave(this);
    } on FormatException catch (issue) {
      if (mounted) setState(() => error = issue.message);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Não foi possível salvar. Tente novamente.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  void dispose() {
    for (final controller in controls.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 490,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                ...widget.body(this),
                if (error.isNotEmpty)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : close,
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: Text(saving ? 'Aguarde…' : 'Salvar'),
        ),
      ],
    ),
  );
}

abstract final class DateFormatDay {
  static String of(DateTime day) => '${shortDate(day)}/${day.year}';
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

Widget addButton(String title, VoidCallback action) => FilledButton.icon(
  onPressed: action,
  icon: const Icon(Icons.add),
  label: Text(title),
);

class RecordTile extends StatelessWidget {
  const RecordTile(
    this.title, {
    this.subtitle,
    this.onTap,
    this.leading,
    this.trailing,
    super.key,
  });
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle!),
    leading: leading,
    trailing: trailing,
    onTap: onTap,
  );
}
