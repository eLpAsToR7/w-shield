import 'package:flutter_test/flutter_test.dart';
import 'package:adsblocker/core/services/filter_list_repository.dart';

void main() {
  group('FilterListRepository.parseHostLine', () {
    test('ligne hosts 0.0.0.0', () {
      expect(FilterListRepository.parseHostLine('0.0.0.0 ads.example.com'),
          'ads.example.com');
    });

    test('ligne hosts 127.0.0.1', () {
      expect(FilterListRepository.parseHostLine('127.0.0.1  tracker.net'),
          'tracker.net');
    });

    test('règle Adblock ||domain^', () {
      expect(FilterListRepository.parseHostLine('||doubleclick.net^'),
          'doubleclick.net');
    });

    test('règle Adblock avec options globales -> gardée', () {
      expect(FilterListRepository.parseHostLine('||ads.example.com^\$third-party'),
          'ads.example.com');
      expect(FilterListRepository.parseHostLine('||track.example.com^\$all'),
          'track.example.com');
    });

    test('règle Adblock scopée ou action -> ignorée (pas de sur-blocage)', () {
      expect(
          FilterListRepository.parseHostLine(
              '||ads.example.com^\$domain=victime.com'),
          isNull);
      expect(
          FilterListRepository.parseHostLine('||example.com^\$removeparam=fbclid'),
          isNull);
      expect(FilterListRepository.parseHostLine('||example.com^\$redirect=noopjs'),
          isNull);
      expect(FilterListRepository.parseHostLine('||example.com^\$~third-party'),
          isNull);
    });

    test('domaine brut', () {
      expect(FilterListRepository.parseHostLine('metrics.example.io'),
          'metrics.example.io');
    });

    test('commentaires et vides ignorés', () {
      expect(FilterListRepository.parseHostLine('# commentaire'), isNull);
      expect(FilterListRepository.parseHostLine('! adblock comment'), isNull);
      expect(FilterListRepository.parseHostLine(''), isNull);
    });

    test('localhost ignoré', () {
      expect(FilterListRepository.parseHostLine('127.0.0.1 localhost'), isNull);
    });

    test('règle cosmétique ignorée par le parseur hosts', () {
      expect(FilterListRepository.parseHostLine('example.com##.ad-banner'), isNull);
      expect(FilterListRepository.parseHostLine('##.generic-ad'), isNull);
    });

    test('règle réseau avec chemin ignorée', () {
      expect(FilterListRepository.parseHostLine('||example.com/ads/'),
          'example.com');
      expect(FilterListRepository.parseHostLine('example.com/tracker.js'), isNull);
    });

    test('wildcard normalisé', () {
      expect(FilterListRepository.parseHostLine('*.ads.example.com'),
          'ads.example.com');
    });
  });
}
