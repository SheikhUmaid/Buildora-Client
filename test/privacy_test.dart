import 'package:biltora_client/features/shared/privacy_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('uses a published Biltora policy when available', () async {
    Uri? requested;
    final page = await legalDocument('privacy', (uri) async {
      requested = uri;
      return '<html data-biltora-page="privacy"><body>Policy update</body></html>';
    });
    expect(requested.toString(), 'https://biltora.com/privacy/');
    expect(page.offline, isFalse);
    expect(page.html, contains('Policy update'));
  });

  test('a home page rewrite cannot replace the privacy policy', () async {
    final page = await legalDocument(
      'privacy',
      (_) async => '<html><body>Landing page</body></html>',
    );
    expect(page.offline, isTrue);
    expect(page.html, contains('Biltora Insight'));
    expect(page.html, contains('href="/delete-account/"'));
    expect(page.html, contains('info@biltora.com'));
    expect(page.html, contains('<style>'));
    expect(page.html, isNot(contains('href="/legal.css"')));
  });

  test('deletion instructions work without a network', () async {
    final page = await legalDocument(
      'delete-account',
      (_) async => throw Exception('Offline'),
    );
    expect(page.offline, isTrue);
    expect(page.html, contains('Delete your account'));
    expect(page.html, contains('mailto:info@biltora.com?subject='));
    expect(page.html, contains('href="/privacy/"'));
  });
}
