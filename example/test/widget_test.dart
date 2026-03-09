import 'package:flutter_test/flutter_test.dart';

import 'package:native_background_example/main.dart';

void main() {
  testWidgets('App renders correctly', (WidgetTester tester) async {
    await tester.pumpWidget(const NativeBackgroundExampleApp());

    // Verify the app title is shown
    expect(find.text('Background Service'), findsOneWidget);

    // Verify START and STOP buttons exist
    expect(find.text('START'), findsOneWidget);
    expect(find.text('STOP'), findsOneWidget);

    // Verify service status text exists
    expect(find.text('SERVICE STOPPED'), findsOneWidget);
  });
}
