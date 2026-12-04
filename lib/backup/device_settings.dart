import '../app/home_screen.dart' show BalancePrivacyStore;
import '../fx/reporting_currency.dart';
import '../insights/month_bounds.dart';
import '../insights/month_start_setting.dart';
import '../payments/message_senders.dart';
import '../theme/app_theme.dart';
import '../theme/tunga_theme.dart';

/// The settings kept on the phone rather than in the data: the theme, the
/// currency totals are in, the day months start, whether balances are hidden
/// and whose messages are read. A backup carries them, and a restore puts
/// them back. The fingerprint lock isn't one: it belongs to this phone's
/// fingerprints.
class DeviceSettings {
  DeviceSettings({
    required this.appTheme,
    required this.reportingCurrency,
    required this.privacyStore,
    this.monthStart,
    this.senders,
  });

  final AppTheme appTheme;
  final ReportingCurrency reportingCurrency;
  final BalancePrivacyStore privacyStore;
  final MonthStartSetting? monthStart;

  /// Android keeps these; null where there's no Android side, as in tests.
  final MessageSenderSettings? senders;

  static const _dark = 'darkMode';
  static const _accent = 'accent';
  static const _currency = 'reportingCurrency';
  static const _monthStart = 'monthStart';
  static const _hidden = 'balancesHidden';
  static const _sender = 'sender.';

  /// Each setting as text. One that can't be read is left out, so the backup
  /// still goes ahead.
  Future<Map<String, String>> read() async {
    final settings = <String, String>{
      _dark: appTheme.isDark ? 'yes' : 'no',
      _accent: appTheme.accent.name,
      _currency: reportingCurrency.code,
      if (monthStart case final start?) _monthStart: start.start.name,
    };
    try {
      settings[_hidden] = await privacyStore.isHidden() ? 'yes' : 'no';
    } on Exception {
      // Left out.
    }
    try {
      final read = await senders?.readSenderSettings() ?? const {};
      for (final MapEntry(:key, :value) in read.entries) {
        settings['$_sender${key.name}'] = value ? 'on' : 'off';
      }
    } on Exception {
      // Left out.
    }
    return settings;
  }

  /// Puts back what [read] gave. Anything missing or unknown, as from an
  /// older version, is left as it is, and one that fails doesn't stop the
  /// rest.
  Future<void> apply(Map<String, String> settings) async {
    final accent = AppAccent.values.asNameMap()[settings[_accent]];
    final dark = settings[_dark];
    if (dark != null) await appTheme.setDark(dark == 'yes');
    if (accent != null) await appTheme.setAccent(accent);
    if (settings[_currency] case final code?) {
      await reportingCurrency.set(code);
    }
    if (MonthStart.values.asNameMap()[settings[_monthStart]]
        case final start?) {
      await monthStart?.set(start);
    }
    if (settings[_hidden] case final hidden?) {
      try {
        await privacyStore.setHidden(hidden == 'yes');
      } on Exception {
        // Stays as it was.
      }
    }
    if (senders case final senders?) {
      for (final sender in MessageSender.values) {
        final saved = settings['$_sender${sender.name}'];
        if (saved == null) continue;
        try {
          await senders.setSenderEnabled(sender, saved == 'on');
        } on Exception {
          // Stays as it was.
        }
      }
    }
  }
}
