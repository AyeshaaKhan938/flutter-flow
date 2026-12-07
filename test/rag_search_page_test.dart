import 'package:flutter_test/flutter_test.dart';
import 'package:kingdom_heirs_discipleship_app/rag_search_page/rag_search_page_widget.dart';

void main() {
  test('empty Ask responses explain the backend status', () {
    expect(emptyAskAnswerMessage('not_live'), contains('coming soon'));
    expect(emptyAskAnswerMessage('not_found'), contains('approved'));
    expect(emptyAskAnswerMessage(''), contains('returned no answer'));
  });
}
