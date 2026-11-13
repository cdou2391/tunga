import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/planned/due_dates.dart';

void main() {
  DateTime day(int year, int month, int date) => calendarDay(year, month, date);

  List<DateTime> between(
    DateTime first,
    Repeat repeat,
    DateTime from,
    DateTime to, {
    DateTime? endsOn,
  }) => dueDatesBetween(
    first: first,
    repeat: repeat,
    from: from,
    to: to,
    endsOn: endsOn,
  ).toList();

  test('monthly on the 31st falls on each month\'s last day', () {
    expect(
      between(
        day(2027, 1, 31),
        Repeat.monthly,
        day(2027, 1, 1),
        day(2027, 5, 31),
      ),
      [
        day(2027, 1, 31),
        day(2027, 2, 28),
        day(2027, 3, 31),
        day(2027, 4, 30),
        day(2027, 5, 31),
      ],
    );
  });

  test('February has 29 days in a leap year', () {
    expect(
      between(
        day(2028, 1, 30),
        Repeat.monthly,
        day(2028, 2, 1),
        day(2028, 3, 31),
      ),
      [day(2028, 2, 29), day(2028, 3, 30)],
    );
  });

  test('a later window gives the same dates as walking from the start', () {
    final first = day(2026, 1, 31);
    final all = between(first, Repeat.monthly, first, day(2027, 12, 31));
    final later = between(
      first,
      Repeat.monthly,
      day(2027, 6, 1),
      day(2027, 8, 31),
    );
    expect(later, [day(2027, 6, 30), day(2027, 7, 31), day(2027, 8, 31)]);
    expect(all.where((due) => later.contains(due)), later);
  });

  test('yearly on 29 February falls on the 28th in other years', () {
    expect(
      between(
        day(2028, 2, 29),
        Repeat.yearly,
        day(2028, 1, 1),
        day(2032, 12, 31),
      ),
      [
        day(2028, 2, 29),
        day(2029, 2, 28),
        day(2030, 2, 28),
        day(2031, 2, 28),
        day(2032, 2, 29),
      ],
    );
  });

  test('weekly, across a month and a year', () {
    expect(
      between(
        day(2026, 12, 24),
        Repeat.weekly,
        day(2026, 12, 1),
        day(2027, 1, 15),
      ),
      [day(2026, 12, 24), day(2026, 12, 31), day(2027, 1, 7), day(2027, 1, 14)],
    );
  });

  test('the end date is the last one, included', () {
    expect(
      between(
        day(2026, 1, 5),
        Repeat.monthly,
        day(2026, 1, 1),
        day(2026, 12, 31),
        endsOn: day(2026, 3, 5),
      ),
      [day(2026, 1, 5), day(2026, 2, 5), day(2026, 3, 5)],
    );
  });

  test('once is just its date, if it\'s in the window', () {
    expect(
      between(day(2026, 6, 1), Repeat.once, day(2026, 1, 1), day(2026, 12, 31)),
      [day(2026, 6, 1)],
    );
    expect(
      between(day(2026, 6, 1), Repeat.once, day(2026, 7, 1), day(2026, 12, 31)),
      isEmpty,
    );
  });

  test('today is Rwanda\'s, whatever the phone\'s zone', () {
    expect(rwandaToday(DateTime.utc(2026, 11, 30, 22, 30)), day(2026, 12, 1));
    expect(rwandaToday(DateTime.utc(2026, 11, 30, 21, 59)), day(2026, 11, 30));
  });

  test('days are stored and read back as they were', () {
    expect(dayKey(day(2026, 3, 9)), '2026-03-09');
    expect(parseDay('2026-03-09'), day(2026, 3, 9));
  });
}
