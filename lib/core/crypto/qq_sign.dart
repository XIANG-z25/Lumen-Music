import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Computes QQ Music CGI `sign` parameter using the zzc SHA-1 permutation.
String qqZzcSign(String text) {
  const part1Indexes = [23, 14, 6, 36, 16, 40, 7, 19];
  const part2Indexes = [16, 1, 32, 12, 19, 27, 8, 5];
  const scrambleValues = [
    89,
    39,
    179,
    150,
    218,
    82,
    58,
    252,
    177,
    52,
    186,
    123,
    120,
    64,
    242,
    133,
    143,
    161,
    121,
    179,
  ];

  final hash = sha1.convert(utf8.encode(text)).toString().toLowerCase();
  final part1 = StringBuffer();
  for (final idx in part1Indexes) {
    if (idx < hash.length) part1.write(hash[idx]);
  }
  final part2 = StringBuffer();
  for (final idx in part2Indexes) {
    if (idx < hash.length) part2.write(hash[idx]);
  }

  final bytes = Uint8List(scrambleValues.length);
  for (var i = 0; i < scrambleValues.length; i++) {
    final hexByte = int.parse(hash.substring(i * 2, i * 2 + 2), radix: 16);
    bytes[i] = scrambleValues[i] ^ hexByte;
  }

  final b64Part = base64Encode(bytes).replaceAll(RegExp(r'[/+=]'), '');
  return 'zzc${part1.toString()}$b64Part${part2.toString()}'.toLowerCase();
}

/// Computes QQ Music GTK / ptqrtoken hash33.
int qqHash33(String value, [int init = 0]) {
  var hash = init;
  for (var i = 0; i < value.length; i++) {
    hash += (hash << 5) + value.codeUnitAt(i);
    hash &= 0x7fffffff;
  }
  return hash;
}
