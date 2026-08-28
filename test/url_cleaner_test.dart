import 'package:adsblocker/core/url_cleaner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final c = UrlCleaner([
    'fbclid',
    'gclid',
    '# commentaire',
    '',
    'mc_eid',
  ]);

  Uri u(String s) => Uri.parse(s);

  test('retire un paramètre de pistage exact', () {
    expect(c.clean(u('https://x.com/a?fbclid=123')).toString(),
        'https://x.com/a');
  });

  test('retire les familles de préfixes (utm_, pk_…)', () {
    expect(
      c.clean(u('https://x.com/p?utm_source=nl&utm_medium=email&id=42'))
          .toString(),
      'https://x.com/p?id=42',
    );
  });

  test('conserve les paramètres légitimes', () {
    expect(c.clean(u('https://x.com/s?q=chat&page=2')), isNull);
  });

  test('préserve le fragment et le port', () {
    expect(
      c.clean(u('https://x.com:8443/a?gclid=1&ok=2#section')).toString(),
      'https://x.com:8443/a?ok=2#section',
    );
  });

  test('URL sans query -> null', () {
    expect(c.clean(u('https://x.com/a')), isNull);
  });

  test('tout retiré -> plus de query', () {
    expect(c.clean(u('https://x.com/a?fbclid=1&gclid=2')).toString(),
        'https://x.com/a');
  });

  test('insensible à la casse', () {
    expect(c.clean(u('https://x.com/a?FBCLID=1')).toString(), 'https://x.com/a');
  });
}
