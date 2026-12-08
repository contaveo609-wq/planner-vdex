import 'package:flutter_test/flutter_test.dart';
import 'package:orbita/domain.dart';
import 'package:timezone/data/latest.dart' as tz;

void main() {
  setUpAll(tz.initializeTimeZones);

  test('preserva data civil e calcula Hoje pelo fuso da conta', () {
    final instant = DateTime.parse('2026-12-08T01:30:00Z');
    expect(dateKey(accountToday('America/Sao_Paulo', instant)), '2026-12-07');
    expect(dateKey(accountToday('Europe/Lisbon', instant)), '2026-12-08');
    expect(dateKey(civilParse('2026-12-07')), '2026-12-07');
  });

  test('recorrências fixas, por intervalo e por meta semanal', () {
    final monday = civilParse('2026-12-07');
    final schedule = {
      'anchor': dateKey(monday),
      'weekdays': [1, 3, 5],
      'every': 3,
    };
    final week = List.generate(7, (index) => plusDays(monday, index));
    expect(
      week.where(
        (day) => checklistDue({...schedule, 'frequency': 'days'}, day),
      ),
      [week[0], week[2], week[4]],
    );
    expect(
      week.where(
        (day) => checklistDue({...schedule, 'frequency': 'interval'}, day),
      ),
      [week[0], week[3], week[6]],
    );
    expect(
      week.where(
        (day) => checklistDue({...schedule, 'frequency': 'quota'}, day),
      ),
      isEmpty,
    );
    final task = Record(
      id: uuid.v4(),
      kind: 'task',
      data: {
        'schedules': [
          {...schedule, 'frequency': 'days', 'from': dateKey(monday)},
          {...schedule, 'frequency': 'interval', 'from': dateKey(week[3])},
        ],
      },
    );
    expect(checklistDue(scheduleOn(task, week[2]), week[2]), isTrue);
    expect(checklistDue(scheduleOn(task, week[4]), week[4]), isFalse);
  });

  test('finanças usa centavos e ajusta o dia 31 em mês curto', () {
    expect(parseCents('1.549,07'), 154907);
    expect(parseCents('10,9'), 1090);
    expect(parseCents('17,059'), isNull);
    final rule = {'anchor': '2026-01-31', 'frequency': 'monthly'};
    expect(financeDue(rule, civilParse('2026-02-28')), isTrue);
    expect(financeDue(rule, civilParse('2026-03-31')), isTrue);
    expect(financeDue(rule, civilParse('2026-03-30')), isFalse);
  });

  test('XP proporcional é limitado e timer exclui intervalos pausados', () {
    expect(xpFor('check', {'actual': 3, 'target': 8}), 3);
    expect(xpFor('check', {'actual': 79, 'target': 8}), 10);
    expect(xpFor('check', {'actual': 0, 'target': 8}), 0);
    final running = {
      'timerSeconds': 22,
      'timerStarted': '2026-12-07T15:00:00Z',
    };
    expect(timerSeconds(running, DateTime.parse('2026-12-07T15:00:45Z')), 67);
    expect(timerSeconds({...running, 'timerStarted': ''}), 22);
  });
}
