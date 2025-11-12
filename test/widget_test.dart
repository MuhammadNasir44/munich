import 'package:flutter_test/flutter_test.dart';

import 'package:munich/main.dart';

void main() {
  testWidgets('Coffee selection screen renders pilot content', (tester) async {
    await tester.pumpWidget(const CoffeeMusePilotApp());

    expect(find.text('CoffeeMuse x Sweet Spot'), findsOneWidget);
    expect(find.textContaining('Pilot · Munich'), findsOneWidget);
    expect(find.text('Espresso Bar'), findsOneWidget);
    expect(find.text('Filter Bar'), findsOneWidget);

    await tester.tap(find.text('Sweetspot Standard'));
    await tester.pumpAndSettle();

    expect(find.text('Recommended Pastry Pairings'), findsOneWidget);
    expect(find.text('Add pairing to checkout'), findsOneWidget);
  });
}
