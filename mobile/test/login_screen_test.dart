import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/auth/login_screen.dart';

void main() {
  testWidgets('login delegates credentials to the Moebios website', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: LoginScreen())),
    );

    expect(find.text('Acesso seguro'), findsOneWidget);
    expect(find.text('Entrar com minha conta'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
}
