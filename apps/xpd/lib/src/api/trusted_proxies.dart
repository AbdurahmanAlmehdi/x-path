import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:xpd/src/api/allowed_origins.dart';

/// The reverse proxies whose `X-Forwarded-For` the engine believes, and for
/// one thing only: telling the browsers apart that the sign-in limiter
/// counts wrong codes for (ADR 0020). Origins, sessions and loopback checks
/// never read the header (ADR 0018, D15).
///
/// Behind a proxy every connection comes from the proxy, so without this all
/// browsers share one bucket and twenty wrong codes from one of them lock
/// out the rest.
class TrustedProxies {
  /// Trusts the proxies in the ranges given.
  const new(this._ranges);

  /// The ranges of [text]: addresses or CIDR ranges (`10.0.0.0/8`,
  /// `fd00::/8`), separated by commas or spaces. Throws a [FormatException]
  /// for anything else.
  factory parse(String text) => TrustedProxies([
    for (final item in text.split(RegExp(r'[\s,]+')))
      if (item.isNotEmpty) AddressRange.parse(item),
  ]);

  /// Trusts no proxy: the limiter counts by connection.
  static const none = TrustedProxies([]);

  final List<AddressRange> _ranges;

  /// Whether no proxy is trusted.
  bool get isEmpty => _ranges.isEmpty;

  /// Whether [address] is one of the trusted proxies.
  bool contains(InternetAddress address) =>
      _ranges.any((range) => range.contains(address));

  /// The address of the client of [request] that the sign-in limiter
  /// counts, or `null` when it is not known.
  ///
  /// When the connection comes from a trusted proxy, the rightmost address
  /// of `X-Forwarded-For` that is not itself a trusted proxy: a proxy
  /// appends the address it saw, so what a client wrote itself sits to the
  /// left of it and is never read. Otherwise the connection's address.
  String? clientOf(Request request) {
    final peer = AllowedOrigins.remoteAddressOf(request);
    final address = peer == null ? null : InternetAddress.tryParse(peer);
    if (address == null || !contains(address)) return peer;
    final forwarded = [
      for (final header
          in request.headersAll['x-forwarded-for'] ?? const <String>[])
        ...header.split(','),
    ];
    for (final hop in forwarded.reversed) {
      final hopAddress = InternetAddress.tryParse(hop.trim());
      if (hopAddress == null) return peer;
      if (!contains(hopAddress)) return hopAddress.address;
    }
    return peer;
  }
}

/// An address and how many of its leading bits a match needs.
class AddressRange {
  /// The range of [network] with a prefix of [bits].
  const new(this.network, this.bits);

  /// `192.168.1.10`, `10.0.0.0/8`, `::1` or `fd00::/8`. Throws a
  /// [FormatException] for anything else.
  factory parse(String text) {
    final [address, ...rest] = text.split('/');
    final network = InternetAddress.tryParse(address);
    if (network == null || rest.length > 1) {
      throw FormatException('"$text" is not an address or a CIDR range.');
    }
    final width = network.rawAddress.length * 8;
    final bits = rest.isEmpty ? width : int.tryParse(rest.single);
    if (bits == null || bits < 0 || bits > width) {
      throw FormatException('"$text" has no valid prefix length.');
    }
    return AddressRange(network, bits);
  }

  /// The address the range starts from.
  final InternetAddress network;

  /// How many leading bits of an address must match [network].
  final int bits;

  /// Whether [address] is in the range. An IPv4 address mapped into IPv6
  /// (`::ffff:a.b.c.d`) matches as the IPv4 address.
  bool contains(InternetAddress address) {
    final want = network.rawAddress;
    final have = _unmapped(address.rawAddress, want.length);
    if (have.length != want.length) return false;
    for (var bit = 0; bit < bits; bit++) {
      final mask = 0x80 >> (bit % 8);
      if (want[bit ~/ 8] & mask != have[bit ~/ 8] & mask) return false;
    }
    return true;
  }

  static Uint8List _unmapped(Uint8List raw, int length) {
    const mapped = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff];
    if (length == 4 && raw.length == 16) {
      for (var i = 0; i < mapped.length; i++) {
        if (raw[i] != mapped[i]) return raw;
      }
      return Uint8List.sublistView(raw, 12);
    }
    return raw;
  }
}
