import 'package:flutter/material.dart';

import 'app/ranga_app.dart';
import 'fx/rate_provider.dart';
import 'fx/reporting_currency.dart';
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
  runApp(
    RangaApp(
      appTheme: appTheme,
      reportingCurrency: reportingCurrency,
      rateProvider: const OpenExchangeRateProvider(),
    ),
  );
}
