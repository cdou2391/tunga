import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/backup/device_settings.dart';
import 'package:tunga/fx/reporting_currency.dart';
import 'package:tunga/insights/month_bounds.dart';
import 'package:tunga/insights/month_start_setting.dart';
import 'package:tunga/payments/message_senders.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../app/app_shell_test.dart' show FakePrivacyStore;
import '../support/fake_app_theme.dart';
import '../support/fake_message_source.dart';

/// A phone's settings, as a backup carries them.
void main() {
  tearDown(() {
    TungaColors.use(lightPalette);
    monthStart = MonthStart.first;
  });

  ({
    DeviceSettings settings,
    FakeAppThemeStore theme,
    FakePrivacyStore privacy,
    FakeMessageSource senders,
    ReportingCurrency currency,
  })
  phone() {
    final theme = FakeAppThemeStore();
    final privacy = FakePrivacyStore();
    final senders = FakeMessageSource();
    final currency = ReportingCurrency();
    return (
      settings: DeviceSettings(
        appTheme: AppTheme(store: theme),
        reportingCurrency: currency,
        privacyStore: privacy,
        monthStart: MonthStartSetting(),
        senders: senders,
      ),
      theme: theme,
      privacy: privacy,
      senders: senders,
      currency: currency,
    );
  }

  test('what one phone has, another gets', () async {
    final old = phone();
    await old.settings.appTheme.setDark(true);
    await old.settings.appTheme.setAccent(AppAccent.values.last);
    await old.currency.set('USD');
    await old.settings.monthStart!.set(MonthStart.values.last);
    old.privacy.hidden = true;
    old.senders.senders[MessageSender.mMoney] = true;
    final saved = await old.settings.read();

    // A new phone, as it starts out.
    TungaColors.use(lightPalette);
    monthStart = MonthStart.first;
    final fresh = phone();
    await fresh.settings.apply(saved);

    expect(fresh.theme.dark, isTrue);
    expect(fresh.theme.accent, AppAccent.values.last);
    expect(fresh.currency.code, 'USD');
    expect(monthStart, MonthStart.values.last);
    expect(fresh.privacy.hidden, isTrue);
    expect(fresh.senders.senders[MessageSender.mMoney], isTrue);
    expect(fresh.senders.senders[MessageSender.bk], isFalse);
  });

  test('anything missing or unknown is left as it is', () async {
    final fresh = phone();
    await fresh.settings.apply({
      'accent': 'purple-ish',
      'monthStart': 'someday',
      'reportingCurrency': 'XXX',
    });

    expect(fresh.theme.dark, isFalse);
    expect(fresh.theme.accent, AppAccent.green);
    expect(fresh.currency.code, 'RWF');
    expect(monthStart, MonthStart.first);
    expect(fresh.privacy.hidden, isFalse);
  });

  test('senders that can\'t be read are left out of the backup', () async {
    final old = phone();
    old.senders.failRead = true;

    final saved = await old.settings.read();
    expect(saved.keys.where((key) => key.startsWith('sender.')), isEmpty);
    expect(saved['darkMode'], 'no');
  });
}
