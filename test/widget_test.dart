import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:udhaar_khata/main.dart';

void main() {
  // Tests have no internet. Stop google_fonts from trying to download
  // the Inter font, so the test doesn't fail on font loading.
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('App starts and shows the title Udhaar Khata', (
    WidgetTester tester,
  ) async {
    // Build the whole app and draw the first frame.
    await tester.pumpWidget(const MyApp());

    // The AppBar on the home screen should show the app name.
    expect(find.text('Udhaar Khata'), findsOneWidget);
  });
}
