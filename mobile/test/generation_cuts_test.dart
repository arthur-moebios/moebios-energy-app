import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/auth/auth_repository.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/network/report_query.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/dashboard/on_grid_card.dart';
import 'package:moebios_mobile/shared/on_grid_energy_flow.dart';

import 'roboto_support.dart';
import 'support.dart';

Map<String, dynamic> _device(String state) =>
    ((fixture('growatt_dashboard_$state.json')['generation_devices'] as List)
            .first
        as Map<String, dynamic>);

/// Every word of every text of [root] is whole (on one line, inside its box),
/// nothing ends in "…", and a unit is never alone on its line.
void _wholeTexts(WidgetTester tester, Finder root, String reason) {
  const units = {'W', 'kW', 'Hz', 'kWh', 'V', 'A'};
  for (final element
      in find.descendant(of: root, matching: find.byType(Text)).evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    final text = paragraph.text.toPlainText();
    expect(paragraph.didExceedMaxLines, isFalse, reason: '$reason: "$text"');
    expect(text, isNot(contains('…')), reason: '$reason: "$text"');
    final words = RegExp(r'\S+').allMatches(text).toList();
    final tops = <RegExpMatch, Set<int>>{};
    for (final word in words) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: word.start, extentOffset: word.end),
      );
      final lines = {for (final box in boxes) box.top.round()};
      tops[word] = lines;
      expect(
        lines,
        hasLength(1),
        reason: '$reason: "${word.group(0)}" of "$text" broken',
      );
      for (final box in boxes) {
        expect(
          box.right,
          lessThanOrEqualTo(paragraph.size.width + 0.5),
          reason: '$reason: "${word.group(0)}" of "$text" runs past its box',
        );
      }
    }
    if (words.length > 1) {
      for (final word in words) {
        if (!units.contains(word.group(0))) {
          continue;
        }
        final line = tops[word]!.single;
        final alone = words.every(
          (other) => other == word || tops[other]!.single != line,
        );
        expect(
          alone,
          isFalse,
          reason: '$reason: "${word.group(0)}" alone on a line in "$text"',
        );
      }
    }
  }
}

void main() {
  setUpAll(() async {
    await initPtBr();
    await loadRoboto();
  });

  group('the card of Início', skip: robotoMissing, () {
    for (final phone in [320.0, 360.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('${phone.round()} dp, letters x$scale: whole, in the '
            'three states, light and dark', (tester) async {
          useNarrowPhone(tester, width: phone, height: 6000);
          addTearDown(tester.view.reset);
          for (final dark in [false, true]) {
            for (final state in ['live', 'night', 'stale']) {
              await tester.pumpWidget(
                MaterialApp(
                  theme: dark ? AppTheme.dark() : AppTheme.light(),
                  home: MediaQuery(
                    data: MediaQueryData(
                      textScaler: TextScaler.linear(scale),
                      disableAnimations: true,
                    ),
                    child: Scaffold(
                      body: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: OnGridCard(device: _device(state)),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pump(const Duration(milliseconds: 300));
              final card = find.byKey(const ValueKey('on-grid-card'));
              _wholeTexts(
                tester,
                card,
                '$state ${dark ? 'dark' : 'light'} ${phone.round()} x$scale',
              );
              expect(tester.takeException(), isNull, reason: state);
              await tester.pumpWidget(const SizedBox());
            }
          }
        });
      }
    }

    testWidgets('the fold "Para o instalador", open, is whole too', (
      tester,
    ) async {
      for (final phone in [320.0, 360.0]) {
        for (final scale in [1.0, 1.3, 2.0]) {
          useNarrowPhone(tester, width: phone, height: 8000);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: MediaQuery(
                data: MediaQueryData(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: true,
                ),
                child: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: OnGridCard(device: _device('stale')),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          await tester.ensureVisible(find.text('Para o instalador'));
          await tester.tap(find.text('Para o instalador'));
          await tester.pumpAndSettle();
          _wholeTexts(
            tester,
            find.byKey(const ValueKey('on-grid-card')),
            'installer ${phone.round()} x$scale',
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        }
      }
    });
  });

  group('the flow of the plant that generates', skip: robotoMissing, () {
    Widget flow(
      double width,
      double scale, {
      String? model,
      double pv = 4562,
      double ac = 4428,
      ThemeData? theme,
    }) => MaterialApp(
      theme: theme ?? AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: OnGridEnergyFlow(
                pvPowerW: pv,
                acPowerW: ac,
                readingIsRecent: true,
                modelLabel: model ?? 'MIN 8000TL-X(E)',
              ),
            ),
          ),
        ),
      ),
    );

    for (final (phone, width) in [(320.0, 244.0), (360.0, 284.0)]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets(
          '${phone.round()} dp, letters x$scale: "Placas", "Inversor", '
          '"Casa e rede" whole, apart, no unit alone',
          (tester) async {
            useNarrowPhone(tester, width: phone);
            addTearDown(tester.view.reset);
            for (final (pv, ac) in [
              (4562.0, 4428.0),
              (481.0, 143.0),
              (12345.0, 0.0),
            ]) {
              await tester.pumpWidget(flow(width, scale, pv: pv, ac: ac));
              await tester.pump(const Duration(milliseconds: 200));
              final root = find.byKey(const ValueKey('on-grid-flow'));
              _wholeTexts(tester, root, '${phone.round()} x$scale $pv/$ac');
              expect(find.text('Placas'), findsOneWidget);
              expect(find.text('Inversor'), findsOneWidget);
              expect(find.text('Casa e rede'), findsOneWidget);
              // The three captions stand apart.
              final columns = [
                for (final title in ['Placas', 'Inversor', 'Casa e rede'])
                  tester.getRect(
                    find
                        .ancestor(
                          of: find.text(title),
                          matching: find.byType(Column),
                        )
                        .first,
                  ),
              ];
              expect(columns[0].overlaps(columns[1]), isFalse);
              expect(columns[1].overlaps(columns[2]), isFalse);
              expect(tester.takeException(), isNull);
              await tester.pumpWidget(const SizedBox());
            }
          },
        );
      }
    }

    testWidgets('the model is not broken at the hyphen', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(flow(284, 1));
      await tester.pump(const Duration(milliseconds: 200));
      final model = find.text('MIN 8000TL‑X(E)');
      expect(model, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(model);
      // "8000TL-X(E)" is one word: one line, or after "MIN" on the next.
      final boxes = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 4, extentOffset: 15),
      );
      expect({for (final box in boxes) box.top.round()}, hasLength(1));
      expect(find.textContaining('TL-'), findsNothing);
    });

    testWidgets('no CC, CA or "ENTRADA" in the captions or the reading of the '
        'screen reader', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(flow(284, 1));
      await tester.pump(const Duration(milliseconds: 200));
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        expect(text.data ?? '', isNot(matches(RegExp(r'\b(CC|CA)\b|ENTRADA'))));
      }
      final label = tester
          .getSemantics(find.byKey(const ValueKey('on-grid-flow')))
          .label;
      expect(label, isNot(matches(RegExp(r'\b(CC|CA)\b'))));
      expect(label, contains('as placas geram 4,56 kW'));
      handle.dispose();
    });
  });

  group('the name of the plant on the top bar', skip: robotoMissing, () {
    for (final phone in [320.0, 360.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('${phone.round()} dp, letters x$scale: whole, no "…"', (
          tester,
        ) async {
          useNarrowPhone(tester, width: phone, height: 800);
          addTearDown(tester.view.reset);
          for (final name in [
            'Planta de Geração',
            'Planta de Exemplo',
            'Sítio Boa Vista',
            'Casa da Praia',
          ]) {
            final api = _Api({2: name});
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  authRepositoryProvider.overrideWithValue(_Auth()),
                  apiClientProvider.overrideWithValue(api),
                  ...averagePeriodStandIn(),
                ],
                child: MediaQuery(
                  data: MediaQueryData(
                    textScaler: TextScaler.linear(scale),
                    size: Size(phone, 800),
                  ),
                  child: const _App(),
                ),
              ),
            );
            for (var i = 0; i < 6; i++) {
              await tester.pump(const Duration(milliseconds: 150));
            }
            final chip = find.byWidgetPredicate(
              (widget) => widget is Text && widget.data == name,
            );
            expect(chip, findsOneWidget, reason: '$name x$scale');
            final paragraph = tester.renderObject<RenderParagraph>(chip);
            expect(
              paragraph.didExceedMaxLines,
              isFalse,
              reason: '$name x$scale',
            );
            for (final word in RegExp(r'\S+').allMatches(name)) {
              final boxes = paragraph.getBoxesForSelection(
                TextSelection(baseOffset: word.start, extentOffset: word.end),
              );
              expect(
                {for (final box in boxes) box.top.round()},
                hasLength(1),
                reason: '"${word.group(0)}" of "$name" x$scale broken',
              );
            }
            expect(tester.takeException(), isNull, reason: '$name x$scale');
            await tester.pumpWidget(const SizedBox());
          }
        });
      }
    }
  });
}

class _Auth extends AuthRepository {
  _Auth() : super();

  @override
  Future<AuthSession?> restore() async => const AuthSession(accessToken: 't');

  @override
  Future<String?> validAccessToken() async => 't';
}

class _Api extends ApiClient {
  _Api(this.names) : super(AuthRepository());

  final Map<int, String> names;
  final calls = <String>[];

  @override
  Future<JsonMap> me() async => {
    'user': {'id': 1, 'name': 'Pessoa Exemplo', 'role': 'super_admin'},
    'selected_plant': {'id': names.keys.first, 'name': names.values.first},
    'requires_plant_selection': false,
  };

  @override
  Future<JsonMap> plants() async => {
    'plants': [
      for (final entry in names.entries) {'id': entry.key, 'name': entry.value},
    ],
  };

  @override
  Future<JsonMap> dashboard(int plantId) async =>
      fixture('growatt_dashboard_stale.json');

  @override
  Future<JsonMap> advisories(int plantId) async =>
      fixture('advisories_generation_stale.json');

  @override
  Future<JsonMap> liveRecent(int plantId, {int minutes = 60}) async => {};

  @override
  Future<JsonMap> energyReport(ReportQuery query) async =>
      fixture('growatt_report.json');
}

class _App extends ConsumerWidget {
  const _App();

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    theme: AppTheme.light(),
    locale: const Locale('pt', 'BR'),
    supportedLocales: const [Locale('pt', 'BR')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    routerConfig: ref.watch(routerProvider),
  );
}
