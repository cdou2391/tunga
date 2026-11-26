import 'package:flutter/material.dart';

import 'app/tunga_app.dart';
import 'fx/rate_provider.dart';
import 'fx/reporting_currency.dart';
import 'insights/month_start_setting.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Before the first frame, so the app doesn't start in the wrong colors.
  final appTheme = AppTheme();
  await appTheme.load();
  final reportingCurrency = ReportingCurrency(
    store: const SecureReportingCurrencyStore(),
  );
  await reportingCurrency.load();
  final monthStart = MonthStartSetting(store: const SecureMonthStartStore());
  await monthStart.load();
  runApp(
    TungaApp(
      appTheme: appTheme,
      reportingCurrency: reportingCurrency,
      monthStart: monthStart,
      rateProvider: const OpenExchangeRateProvider(),
    ),
  );
}
