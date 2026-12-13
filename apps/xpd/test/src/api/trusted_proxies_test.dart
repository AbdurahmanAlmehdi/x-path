import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:xpd/xpd.dart';

/// A connection from [remoteAddress].
class _Connection implements HttpConnectionInfo {
  const new(this.remoteAddress);

  @override
  final InternetAddress remoteAddress;

  @override
  int get localPort => 7480;

  @override
  int get remotePort => 50000;
}

Request _request(String? peer, {List<String> forwardedFor = const []}) =>
    Request(
      'POST',
      Uri.parse('http://127.0.0.1:7480/api/v1/session'),
      headers: {'x-forwarded-for': forwardedFor},
      context: {
        if (peer != null)
          'shelf.io.connection_info': _Connection(InternetAddress(peer)),
      },
    );

void main() {
  group('AddressRange', () {
    test('matches addresses and CIDR ranges of either family', () {
      final single = AddressRange.parse('192.168.1.10');
      final network = AddressRange.parse('10.0.0.0/8');
      final odd = AddressRange.parse('172.16.0.0/12');
      final v6 = AddressRange.parse('fd00::/8');
      final everything = AddressRange.parse('0.0.0.0/0');

      expect(single.contains(InternetAddress('192.168.1.10')), isTrue);
      expect(single.contains(InternetAddress('192.168.1.11')), isFalse);
      expect(network.contains(InternetAddress('10.200.3.4')), isTrue);
      expect(network.contains(InternetAddress('11.0.0.1')), isFalse);
      expect(odd.contains(InternetAddress('172.31.255.255')), isTrue);
      expect(odd.contains(InternetAddress('172.32.0.0')), isFalse);
      expect(v6.contains(InternetAddress('fd12:3456::1')), isTrue);
      expect(v6.contains(InternetAddress('fe80::1')), isFalse);
      expect(v6.contains(InternetAddress('10.0.0.1')), isFalse);
      expect(everything.contains(InternetAddress('8.8.8.8')), isTrue);
    });

    test('matches an IPv4 address mapped into IPv6 as IPv4', () {
      final range = AddressRange.parse('127.0.0.1');

      expect(range.contains(InternetAddress('::ffff:127.0.0.1')), isTrue);
      expect(range.contains(InternetAddress('::ffff:127.0.0.2')), isFalse);
      expect(range.contains(InternetAddress('::1')), isFalse);
    });

    test('refuses what is not an address or a range', () {
      for (final text in ['proxy', '10.0.0.0/33', '::1/129', '1.2.3.4/x']) {
        expect(
          () => AddressRange.parse(text),
          throwsFormatException,
          reason: text,
        );
      }
      expect(
        () => AddressRange.parse('1.2.3.4/8/8'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            '"1.2.3.4/8/8" is not an address or a CIDR range.',
          ),
        ),
      );
    });
  });

  group('TrustedProxies', () {
    test('parses a list separated by commas or spaces', () {
      final proxies = TrustedProxies.parse(' 127.0.0.1, ::1  10.0.0.0/8 ');

      expect(proxies.isEmpty, isFalse);
      expect(proxies.contains(InternetAddress('10.1.1.1')), isTrue);
      expect(proxies.contains(InternetAddress('::1')), isTrue);
      expect(proxies.contains(InternetAddress('192.0.2.1')), isFalse);
      expect(TrustedProxies.parse('').isEmpty, isTrue);
      expect(TrustedProxies.none.isEmpty, isTrue);
    });

    test('names the connection when it does not come from a proxy', () {
      final proxies = TrustedProxies.parse('127.0.0.1');

      expect(
        proxies.clientOf(_request('192.0.2.9', forwardedFor: ['203.0.113.1'])),
        '192.0.2.9',
      );
      expect(TrustedProxies.none.clientOf(_request('127.0.0.1')), '127.0.0.1');
      expect(proxies.clientOf(_request(null)), isNull);
    });

    test('names the rightmost forwarded address that is not a proxy', () {
      final proxies = TrustedProxies.parse('127.0.0.1, 10.0.0.0/8');

      expect(
        proxies.clientOf(
          _request(
            '127.0.0.1',
            forwardedFor: ['198.51.100.1, 203.0.113.5', '10.0.0.2'],
          ),
        ),
        '203.0.113.5',
        reason: 'what a client wrote itself is to the left and never read',
      );
    });

    test('names the proxy when the header is missing, all proxies or '
        'unreadable', () {
      final proxies = TrustedProxies.parse('127.0.0.1, 10.0.0.0/8');

      expect(proxies.clientOf(_request('127.0.0.1')), '127.0.0.1');
      expect(
        proxies.clientOf(_request('127.0.0.1', forwardedFor: ['10.0.0.3'])),
        '127.0.0.1',
      );
      expect(
        proxies.clientOf(
          _request('127.0.0.1', forwardedFor: ['203.0.113.5, unknown']),
        ),
        '127.0.0.1',
      );
    });
  });
}
