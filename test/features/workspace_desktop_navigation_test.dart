import 'package:flutter/material.dart';
import 'package:flutter_app/features/home/presentation/workspace_desktop_navigation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final width in [500.0, 1200.0]) {
    testWidgets('editor follows the original responsive route at width $width',
        (tester) async {
      // MediaQuery reads the view metrics, not merely the test surface size.
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey<_HarnessState>();
      await tester.pumpWidget(MaterialApp(home: _Harness(key: key)));
      await tester.pumpAndSettle();
      expect(MediaQuery.sizeOf(key.currentContext!).width, width);
      expect(find.text('Desktop sidebar'),
          width >= 900 ? findsOneWidget : findsNothing);

      await tester.tap(find.text('Open editor'));
      await tester.pumpAndSettle();
      expect(find.text('Editor'), findsOneWidget);
      expect(find.text('Desktop sidebar'),
          width >= 900 ? findsOneWidget : findsNothing);

      if (width >= 900) {
        expect(key.currentState!.desktopEditorBlocksAdd, isTrue);
        key.currentState!.refreshRoot();
        await tester.pumpAndSettle();
        expect(find.text('Editor'), findsOneWidget,
            reason: 'a settings refresh must not discard an open editor');
      }

      await tester.tap(find.text('Close editor'));
      await tester.pumpAndSettle();
      expect(find.text('Open editor'), findsOneWidget);
      expect(key.currentState!.desktopEditorBlocksAdd, isFalse);
    });
  }
}

class _Harness extends StatefulWidget {
  const _Harness({super.key});
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness>
    with WorkspaceDesktopNavigation<_Harness> {
  @override
  void initState() {
    super.initState();
    initializeWorkspaceDesktopNavigation();
  }

  @override
  void dispose() {
    disposeWorkspaceDesktopNavigation();
    super.dispose();
  }

  void refreshRoot() => setState(refreshDesktopCollectionRootIfNeeded);

  @override
  Widget build(BuildContext context) {
    final body = Center(
      child: TextButton(
        onPressed: () async {
          await pushWorkspaceOrderEditor(MaterialPageRoute<void>(
            builder: (editorContext) => Scaffold(
              appBar: AppBar(title: const Text('Editor')),
              body: Center(child: TextButton(
                onPressed: () => Navigator.of(editorContext).pop(),
                child: const Text('Close editor'),
              )),
            ),
          ));
        },
        child: const Text('Open editor'),
      ),
    );
    return Scaffold(
      body: MediaQuery.sizeOf(context).width >= 900
          ? Row(children: [
              const SizedBox(width: 240, child: Text('Desktop sidebar')),
              Expanded(child: buildWorkspaceDesktopContent(
                tabBody: body,
                buildToolPage: (_) => const SizedBox.shrink(),
              )),
            ])
          : body,
    );
  }
}
