import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/custom_code/widgets/pathway_cover.dart';

void main() {
  testWidgets('90-day pathway shows a temporary title cover', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PathwayCover(
            pathwayId: 'journey-into-discipleship-evangelism',
            height: 200,
          ),
        ),
      ),
    );

    expect(find.text('90-DAY JOURNEY'), findsOneWidget);
    expect(find.text('INTO DISCIPLESHIP'), findsOneWidget);
    expect(find.text('& EVANGELISM'), findsOneWidget);
    expect(find.text('Temporary cover preview'), findsOneWidget);
  });
}
