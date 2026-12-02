import 'package:flutter_app/features/imports/domain/screenshot_layout_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('split deadline clock preserves caller-specific distance threshold', () {
    const date = ScreenshotTextLine(text: '2026-12-02', left: 10, top: 100, right: 65, bottom: 120);
    const clock = ScreenshotTextLine(text: '14:30', left: 67, top: 100, right: 100, bottom: 120);
    final match = RegExp(r'(\d{4})-(\d{2})-(\d{2})(?: (\d{2}):(\d{2}))?').firstMatch(date.text)!;
    final pattern = RegExp(r'^(\d{2}):(\d{2})$');
    expect(parseScreenshotDeadlineMatch(match: match, line: date,
        prepared: [date, clock], clockPattern: pattern, minimumClockOffset: 55),
        (DateTime(2026, 12, 2, 14, 30), true));
    expect(parseScreenshotDeadlineMatch(match: match, line: date,
        prepared: [date, clock], clockPattern: pattern, minimumClockOffset: 60),
        (DateTime(2026, 12, 2), false));
  });
}
