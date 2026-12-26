import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:teapodstream/ui/screens/add_config_screen.dart';
import 'package:teapodstream/ui/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    for (final weight in [
      FontWeight.w400,
      FontWeight.w500,
      FontWeight.w600,
      FontWeight.w700,
    ]) {
      AppTheme.mono(weight: weight);
      AppTheme.sans(weight: weight);
    }
    await GoogleFonts.pendingFonts();
  });

  Future<void> pumpImport(WidgetTester tester, Size size, double scale) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const AddConfigScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final size in [const Size(320, 568), const Size(390, 800)]) {
    testWidgets('QR target is labelled and accessible on $size', (
      tester,
    ) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await pumpImport(tester, size, 2);
      final qr = find.byTooltip('Сканировать QR-код');
      expect(qr.hitTestable(), findsOneWidget);
      final target = tester.getSize(qr);
      expect(target.width, greaterThanOrEqualTo(48));
      expect(target.height, greaterThanOrEqualTo(48));
      final data = tester.getSemantics(qr).getSemanticsData();
      expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
      expect(data.tooltip, 'Сканировать QR-код');
      await tester.scrollUntilVisible(
        find.text('ДОБАВИТЬ'),
        80,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('ДОБАВИТЬ').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('collapsing the header preserves the focused input', (
    tester,
  ) async {
    await pumpImport(tester, const Size(390, 800), 1);
    expect(find.text('ADD CONFIG'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'https://example.test/sub');
    tester.view.viewInsets = const FakeViewPadding(bottom: 340);
    await tester.pumpAndSettle();
    expect(find.text('ADD CONFIG'), findsNothing);
    final editor = tester.widget<EditableText>(find.byType(EditableText));
    expect(editor.focusNode.hasFocus, isTrue);
    expect(editor.controller.text, 'https://example.test/sub');
    expect(tester.takeException(), isNull);
  });
}
