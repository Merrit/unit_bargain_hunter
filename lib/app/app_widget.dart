import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../calculator/calculator_cubit/calculator_cubit.dart';
import '../calculator/calculator_page.dart';
import '../purchases/pages/purchase_successful_page.dart';
import '../purchases/pages/purchases_page.dart';
import '../settings/settings.dart';
import '../shortcuts/app_shortcuts.dart';
import '../src/generated/i18n/app_localizations.dart';
import '../window/window.dart';

export 'cubit/app_cubit.dart';

class AppWidget extends StatefulWidget {
  const AppWidget({super.key});

  @override
  State<AppWidget> createState() => _AppWidgetState();
}

class _AppWidgetState extends State<AppWidget> {
  @override
  void initState() {
    super.initState();
    AppWindow.instance?.runBeforeExit(context.read<CalculatorCubit>().syncData);
  }

  @override
  Widget build(BuildContext context) {
    return AppShortcuts(
      child: BlocBuilder<SettingsCubit, SettingsState>(
        builder: (context, state) {
          return MaterialApp(
            title: 'Unit Bargain Hunter',
            debugShowCheckedModeBanner: false,
            theme: state.theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            // Some packages still use the Material library bundled with Flutter.
            // This passes our theme on to them.
            builder: (context, child) {
              // ignore: deprecated_member_use
              return MaterialUiCompatibilityBridge(child: child!);
            },
            routes: {
              CalculatorPage.id: (context) => CalculatorPage(),
              PurchasesPage.id: (context) => const PurchasesPage(),
              PurchaseSuccessfulPage.id: (context) =>
                  const PurchaseSuccessfulPage(),
              SettingsPage.id: (context) => const SettingsPage(),
            },
            home: CalculatorPage(),
          );
        },
      ),
    );
  }
}
