import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_photo.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_plate_editor.dart';
import 'package:sikayet_uygulamasi/features/shared/keyboard.dart';
import 'package:sikayet_uygulamasi/portals/portal_security_guard.dart';

final _photo = QuickPhoto(
  path: 'a.png',
  bytes: base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  ),
);

const _box = DetectedPlateBox(
  plate: '34 ABC 123',
  left: 1270,
  top: 2460,
  width: 460,
  height: 100,
  imageWidth: 3000,
  imageHeight: 4000,
);

/// Opens the editor over another page, as "Hayır, düzelt" does.
Future<void> _tapCorrect(WidgetTester tester) async {
  tester.view.physicalSize = const Size(412, 892);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => QuickPlateEditor(
                current: '34 ABC 123',
                photo: _photo,
                readPlates: const [_box],
              ),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump();
}

void main() {
  testWidgets('the keyboard opens after the page change, not during it',
      (tester) async {
    await _tapCorrect(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('a web page makes room for the keyboard in one step',
      (tester) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const page = Key('page');
    await tester.pumpWidget(
      const MaterialApp(
        home: SettledKeyboardSpace(child: SizedBox.expand(key: page)),
      ),
    );
    final heights = [tester.getSize(find.byKey(page)).height];
    Future<void> keyboard(double height) async {
      tester.view.viewInsets = FakeViewPadding(bottom: height);
      await tester.pump(const Duration(milliseconds: 16));
      final now = tester.getSize(find.byKey(page)).height;
      if (now != heights.last) heights.add(now);
    }

    for (var i = 1; i <= 30; i++) {
      await keyboard(i * 10);
    }
    expect(heights, [892]);
    await tester.pump(SettledKeyboardSpace.settleTime);
    await keyboard(300);
    expect(heights, [892, 592]);
    // Closing: the page fills the uncovered part at once.
    for (var i = 29; i >= 0; i--) {
      await keyboard(i * 10);
    }
    await tester.pump(SettledKeyboardSpace.settleTime);
    await keyboard(0);
    expect(heights, [892, 592, 892]);
  });

  test('a photo report keeps the other fields of the form', () {
    AutofillFieldReport field(String key, String status) =>
        AutofillFieldReport.fromJson({
          'key': key,
          'label': key,
          'status': status,
          'mandatory': false,
          'detail': '',
        });
    AutofillExecutionReport report(List<AutofillFieldReport> fields) =>
        AutofillExecutionReport(ok: true, fields: fields, warnings: const []);
    final form = report([field('description', 'filled'), field('photo', 'manual')]);

    final uploaded = form.updatedBy(report([field('photo', 'filled')]));
    expect(uploaded.fields.map((f) => f.key), ['description', 'photo']);
    expect(uploaded.fields.map((f) => f.status), ['filled', 'filled']);
    expect(uploaded.ok, isTrue);

    final incomplete = report([field('city', 'missing'), field('photo', 'manual')])
        .updatedBy(report([field('photo', 'filled')]));
    expect(incomplete.ok, isFalse);
    expect(incomplete.warnings, ['city']);

    // The next step of the form has other fields and replaces the list.
    final nextStep = report([field('name', 'filled')]);
    expect(form.updatedBy(nextStep), same(nextStep));
  });
}
