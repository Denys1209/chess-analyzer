import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'presentation/providers/app_providers.dart';
import 'presentation/screens/home_screen.dart';
import 'presentation/screens/insights_screen.dart';
import 'presentation/screens/learning_screen.dart';
import 'presentation/theme/app_palette.dart';

/// Root application widget with dark Material 3 styling.
class ChessAnalyzerApp extends StatelessWidget {
  const ChessAnalyzerApp({super.key});

  static const SystemUiOverlayStyle darkOverlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Color(0xFF1E293B),
    systemNavigationBarIconBrightness: Brightness.light,
  );

  static ThemeData buildDarkTheme() {
    const palette = AppPalette.dark;

    final colorScheme = ColorScheme.fromSeed(
      seedColor: palette.emerald,
      brightness: Brightness.dark,
      primary: palette.emerald,
      secondary: palette.emeraldLight,
      surface: palette.surface,
    );

    final textTheme = TextTheme(
      headlineSmall: TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: palette.textPrimary,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: palette.textPrimary,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: palette.textPrimary,
      ),
      titleSmall: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: palette.textPrimary,
      ),
      bodyLarge: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: palette.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: palette.textSecondary,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        height: 1.35,
        color: palette.textMuted,
      ),
      labelLarge: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: palette.textPrimary,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: palette.textSubtle,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
        color: palette.textMuted,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: palette.background,
      extensions: const <ThemeExtension<dynamic>>[palette],
      appBarTheme: AppBarTheme(
        backgroundColor: palette.background,
        foregroundColor: palette.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: darkOverlayStyle,
      ),
      cardTheme: CardThemeData(
        color: palette.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: palette.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.surface,
        hintStyle: TextStyle(color: palette.textMuted),
        prefixIconColor: palette.textMuted,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: palette.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: palette.emerald, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: palette.emerald,
          foregroundColor: const Color(0xFF022C22),
          minimumSize: const Size(48, 44),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.emeraldLight,
          minimumSize: const Size(48, 44),
          side: BorderSide(color: palette.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.surface,
        indicatorColor: palette.emerald.withValues(alpha: 0.2),
        surfaceTintColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>((states) {
          final isSelected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? palette.emeraldLight : palette.textMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith<IconThemeData>((states) {
          final isSelected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: isSelected ? palette.emeraldLight : palette.textMuted,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: palette.surface,
        indicatorColor: palette.emerald.withValues(alpha: 0.2),
        selectedIconTheme: IconThemeData(color: palette.emeraldLight),
        unselectedIconTheme: IconThemeData(color: palette.textMuted),
        selectedLabelTextStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: palette.emeraldLight,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: palette.textMuted,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: darkOverlayStyle,
      child: MaterialApp(
        title: 'Chess Analyzer',
        debugShowCheckedModeBanner: false,
        theme: buildDarkTheme(),
        home: const MainNavigationShell(),
      ),
    );
  }
}

/// Top-level 3-tab navigation shell switching between Games, Learning, and Insights.
class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({super.key, this.initialIndex = 0});

  final int initialIndex;

  @override
  ConsumerState<MainNavigationShell> createState() =>
      _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell> {
  @override
  void initState() {
    super.initState();
    if (widget.initialIndex != 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(activeNavTabProvider.notifier).state = widget.initialIndex;
      });
    }
  }

  void _onDestinationSelected(int index) {
    final current = ref.read(activeNavTabProvider);
    if (index == current) return;
    HapticFeedback.selectionClick();
    ref.read(activeNavTabProvider.notifier).state = index;
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final selectedIndex = ref.watch(activeNavTabProvider).clamp(0, 2);
    final isWide = MediaQuery.sizeOf(context).width >= 840;
    final content = IndexedStack(
      index: selectedIndex,
      children: [
        const HomeScreen(),
        LearningScreen(isActiveTab: selectedIndex == 1),
        const InsightsScreen(),
      ],
    );

    if (isWide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              key: const Key('main_navigation_rail'),
              selectedIndex: selectedIndex,
              onDestinationSelected: _onDestinationSelected,
              labelType: NavigationRailLabelType.all,
              groupAlignment: -0.85,
              destinations: const [
                NavigationRailDestination(
                  icon: Icon(
                    Icons.grid_view_outlined,
                    key: Key('nav_games'),
                  ),
                  selectedIcon: Icon(
                    Icons.grid_view_rounded,
                    key: Key('nav_games'),
                  ),
                  label: Text('Games'),
                ),
                NavigationRailDestination(
                  icon: Icon(
                    Icons.school_outlined,
                    key: Key('nav_learning'),
                  ),
                  selectedIcon: Icon(
                    Icons.school_rounded,
                    key: Key('nav_learning'),
                  ),
                  label: Text('Learning'),
                ),
                NavigationRailDestination(
                  icon: Icon(
                    Icons.insights_outlined,
                    key: Key('nav_insights'),
                  ),
                  selectedIcon: Icon(
                    Icons.insights_rounded,
                    key: Key('nav_insights'),
                  ),
                  label: Text('Insights'),
                ),
              ],
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: palette.border,
            ),
            Expanded(child: content),
          ],
        ),
      );
    }

    return Scaffold(
      body: content,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border(
            top: BorderSide(color: palette.border, width: 1),
          ),
        ),
        child: SafeArea(
          top: false,
          child: NavigationBar(
            key: const Key('main_navigation_bar'),
            height: 64,
            selectedIndex: selectedIndex,
            onDestinationSelected: _onDestinationSelected,
            destinations: const [
              NavigationDestination(
                key: Key('nav_games'),
                icon: Icon(Icons.grid_view_outlined),
                selectedIcon: Icon(Icons.grid_view_rounded),
                label: 'Games',
              ),
              NavigationDestination(
                key: Key('nav_learning'),
                icon: Icon(Icons.school_outlined),
                selectedIcon: Icon(Icons.school_rounded),
                label: 'Learning',
              ),
              NavigationDestination(
                key: Key('nav_insights'),
                icon: Icon(Icons.insights_outlined),
                selectedIcon: Icon(Icons.insights_rounded),
                label: 'Insights',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
