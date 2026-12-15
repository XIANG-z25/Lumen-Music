import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:pointycastle/export.dart' as pc;

const int kgAppId = 1005;
const int kgClientVer = 20489;
const int kgSrcAppId = 2919;

const String _kgWebSalt = 'NVPh5oo715z5DIWAeQlhMDsWXXQV4hwt';
const String _kgAndroidSalt = 'OIlwieks28dk2k092lksi2UIkp';
const String _kgUrlKeySalt = '57ae12eb6890223e355ccfcb74edf70d';
const String _kgCloudKeySalt = 'ebd1ac3134c880bda6a2194537843caa0162e2e7';

const String _kgPublicRsaPem = '''-----BEGIN PUBLIC KEY-----
MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQDIAG7QOELSYoIJvTFJhMpe1s/gbjDJX51HBNnEl5HXqTW6lQ7LC8jr9fWZTwusknp+sVGzwd40MwP6U5yDE27M/X1+UR4tvOGOqp94TJtQ1EPnWGWXngpeIW5GxoQGao1rmYWAu6oi1z9XkChrsUdC6DJE5E221wf/4WLFxwAtRQIDAQAB
-----END PUBLIC KEY-----''';

String kgMd5Hex(String input) =>
    md5.convert(utf8.encode(input)).toString().toLowerCase();

String kgCalculateMid(String guid) {
  final digest = kgMd5Hex(guid);
  return BigInt.parse(digest, radix: 16).toString();
}

String kgSignatureWeb(Map<String, dynamic> params, [String data = '']) {
  final items =
      params.entries.map((e) => '${e.key}=${e.value}').toList()..sort();
  return kgMd5Hex('$_kgWebSalt${items.join()}$data$_kgWebSalt');
}

String kgSignatureAndroid(Map<String, dynamic> params, [String data = '']) {
  final keys = params.keys.toList()..sort();
  final sb = StringBuffer();
  for (final k in keys) {
    final v = params[k];
    final vs = (v is Map || v is List) ? jsonEncode(v) : v.toString();
    sb.write('$k=$vs');
  }
  return kgMd5Hex('$_kgAndroidSalt${sb.toString()}$data$_kgAndroidSalt');
}

String kgSignatureRegister(Map<String, dynamic> params) {
  final values = params.values.map((v) => v.toString()).toList()..sort();
  return kgMd5Hex('1014${values.join()}1014');
}

String kgSignUrlKey(String hash, String mid, int userid, [int appid = kgAppId]) =>
    kgMd5Hex('$hash$_kgUrlKeySalt$appid$mid$userid');

String kgSignParamsKey(
  String data, {
  int appid = kgAppId,
  int clientver = kgClientVer,
}) =>
    kgMd5Hex('$appid$_kgAndroidSalt$clientver$data');

String kgSignCloudKey(String hash, [int pid = 20026]) =>
    kgMd5Hex('musicclound${hash.toLowerCase()}$pid$_kgCloudKeySalt');

String _kgRandomKey([int length = 6]) {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final rng = Random.secure();
  return List.generate(length, (_) => chars[rng.nextInt(chars.length)]).join();
}

({String key, Uint8List cipherBytes, String base64Str}) kgPlaylistAesEncrypt(
  Object data,
) {
  final jsonStr = data is String ? data : jsonEncode(data);
  final key = _kgRandomKey(6);
  final md5Hex = kgMd5Hex(key);
  final aesKey = Uint8List.fromList(utf8.encode(md5Hex.substring(0, 16)));
  final iv = Uint8List.fromList(utf8.encode(md5Hex.substring(16, 32)));
  final cipher = kgAesCbcEncrypt(Uint8List.fromList(utf8.encode(jsonStr)), aesKey, iv);
  return (key: key, cipherBytes: cipher, base64Str: base64Encode(cipher));
}

dynamic kgPlaylistAesDecrypt(Uint8List cipherBytes, String key) {
  final md5Hex = kgMd5Hex(key);
  final aesKey = Uint8List.fromList(utf8.encode(md5Hex.substring(0, 16)));
  final iv = Uint8List.fromList(utf8.encode(md5Hex.substring(16, 32)));
  final plainBytes = kgAesCbcDecrypt(cipherBytes, aesKey, iv);
  final text = utf8.decode(plainBytes, allowMalformed: true).trim();
  try {
    return jsonDecode(text);
  } catch (_) {
    return text;
  }
}

pc.RSAPublicKey _kgPublicKey() =>
    enc.RSAKeyParser().parse(_kgPublicRsaPem) as pc.RSAPublicKey;

String kgRsaPkcs1Hex(String plain) {
  final key = _kgPublicKey();
  final engine = pc.PKCS1Encoding(pc.RSAEngine())
    ..init(true, pc.PublicKeyParameter<pc.RSAPublicKey>(key));
  final out = engine.process(Uint8List.fromList(utf8.encode(plain)));
  return out.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

Uint8List _pkcs7Pad(Uint8List data, int blockSize) {
  final pad = blockSize - (data.length % blockSize);
  final out = Uint8List(data.length + pad);
  out.setAll(0, data);
  for (var i = data.length; i < out.length; i++) {
    out[i] = pad;
  }
  return out;
}

Uint8List _pkcs7Unpad(Uint8List data) {
  if (data.isEmpty) return data;
  final pad = data.last;
  if (pad < 1 || pad > 16 || pad > data.length) return data;
  return data.sublist(0, data.length - pad);
}

Uint8List kgAesCbcEncrypt(Uint8List plain, Uint8List key, Uint8List iv) {
  final cipher = pc.CBCBlockCipher(pc.AESEngine())
    ..init(true, pc.ParametersWithIV(pc.KeyParameter(key), iv));
  final padded = _pkcs7Pad(plain, 16);
  final out = Uint8List(padded.length);
  for (var offset = 0; offset < padded.length; offset += 16) {
    cipher.processBlock(padded, offset, out, offset);
  }
  return out;
}

Uint8List kgAesCbcDecrypt(Uint8List encrypted, Uint8List key, Uint8List iv) {
  final cipher = pc.CBCBlockCipher(pc.AESEngine())
    ..init(false, pc.ParametersWithIV(pc.KeyParameter(key), iv));
  final out = Uint8List(encrypted.length);
  for (var offset = 0; offset < encrypted.length; offset += 16) {
    cipher.processBlock(encrypted, offset, out, offset);
  }
  return _pkcs7Unpad(out);
}

/// Decodes Kugou base64-encoded `.krc` (XOR + zlib) into raw KRC text.
String kgDecodeKrc(String b64Content) {
  if (b64Content.trim().isEmpty) return '';
  final raw = base64Decode(b64Content.trim());
  if (raw.length <= 4) return '';
  const enKey = [
    64, 71, 97, 119, 94, 50, 116, 71,
    81, 54, 49, 45, 206, 210, 110, 105,
  ];
  final body = Uint8List.fromList(raw.sublist(4));
  for (var i = 0; i < body.length; i++) {
    body[i] ^= enKey[i % enKey.length];
  }
  try {
    return utf8.decode(zlib.decode(body));
  } catch (_) {
    return '';
  }
}

String _formatLrcTag(int ms) {
  final safe = ms < 0 ? 0 : ms;
  final min = (safe ~/ 60000).toString().padLeft(2, '0');
  final sec = ((safe % 60000) ~/ 1000).toString().padLeft(2, '0');
  final cs = ((safe % 1000) ~/ 10).toString().padLeft(2, '0');
  return '[$min:$sec.$cs]';
}

/// Converts KRC timestamped lines `[startMs,durMs]<...>word` to standard `[mm:ss.xx]line` LRC.
String kgConvertKrcToLrc(String krcText) {
  if (krcText.isEmpty) return '';
  final offsetMatch = RegExp(
    r'^\s*\[offset:([+-]?\d+)\]\s*$',
    caseSensitive: false,
    multiLine: true,
  ).firstMatch(krcText);
  final offsetMs = int.tryParse(offsetMatch?.group(1) ?? '0') ?? 0;

  final lineRegex = RegExp(r'^\[(\d+),(\d+)\](.*)$');
  final tagRegex = RegExp(r'<[^>]*>');
  final parsed = <({int startMs, int durMs, String text})>[];
  for (final rawLine in krcText.split(RegExp(r'\r?\n'))) {
    final trimmed = rawLine.trim();
    if (trimmed.isEmpty) continue;
    final match = lineRegex.firstMatch(trimmed);
    if (match == null) continue;
    final rawMs = int.tryParse(match.group(1) ?? '0') ?? 0;
    final durMs = int.tryParse(match.group(2) ?? '0') ?? 0;
    final cleanText = (match.group(3) ?? '').replaceAll(tagRegex, '').trim();
    if (cleanText.isEmpty) continue;
    final adjustedStart = (rawMs - offsetMs).clamp(0, 86400000);
    parsed.add((startMs: adjustedStart, durMs: durMs, text: cleanText));
  }

  final out = StringBuffer();
  for (var i = 0; i < parsed.length; i++) {
    final cur = parsed[i];
    out.writeln('${_formatLrcTag(cur.startMs)}${cur.text}');
    if (cur.durMs > 0) {
      final lineEndMs = cur.startMs + cur.durMs;
      final nextStart = i + 1 < parsed.length ? parsed[i + 1].startMs : null;
      if (nextStart == null || nextStart > lineEndMs + 800) {
        out.writeln(_formatLrcTag(lineEndMs));
      }
    }
  }
  return out.toString();
}
