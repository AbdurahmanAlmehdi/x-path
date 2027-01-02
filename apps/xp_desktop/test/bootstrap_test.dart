import 'package:bloc/bloc.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xp_desktop/bootstrap.dart';

void main() {
  group('fontLicenses', () {
    testWidgets('names the IBM Plex fonts and their licence', (tester) async {
      final entry = await tester.runAsync(() => fontLicenses().first);
      expect(entry!.packages, ['IBM Plex Sans', 'IBM Plex Mono']);
      expect(
        entry.paragraphs.map((paragraph) => paragraph.text).join(' '),
        contains('SIL Open Font License'),
      );
    });
  });

  group('bootstrap', () {
    testWidgets('installs the observer and runs the built widget', (
      tester,
    ) async {
      final onError = FlutterError.onError;
      final observer = Bloc.observer;
      addTearDown(() {
        FlutterError.onError = onError;
        Bloc.observer = observer;
      });

      await bootstrap(() => const SizedBox(key: Key('built')));

      expect(Bloc.observer, isA<AppBlocObserver>());
      expect(find.byKey(const Key('built')), findsOneWidget);
      expect(
        () => FlutterError.onError!(
          FlutterErrorDetails(exception: Exception('oops')),
        ),
        returnsNormally,
      );
    });
  });
}
