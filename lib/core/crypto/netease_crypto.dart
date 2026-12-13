import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:pointycastle/export.dart' as pc;

/// Implements NetEase Cloud Music `weapi` and `eapi` request encryption.
class NeteaseCrypto {
  NeteaseCrypto._();

  static const String _presetKey = '0CoJUm6Qyw8W8jud';
  static const String _iv = '0102030405060708';
  static const String _base62 =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  static const String _eapiKey = 'e82ckenh8dichen8';

  static final BigInt _rsaModulus = BigInt.parse(
    '00e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7'
    'b725152b3ab17a876aea8a5aa76d2e417629ec4ee341f56135fccf695280'
    '104e0312ecbda92557c93870114af6c9d05c4f7f0c3685b7a46bee255932'
    '575cce10b424d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b'
    '3ece0462db0a22b8e7',
    radix: 16,
  );
  static final BigInt _rsaExponent = BigInt.parse('010001', radix: 16);

  static String _randomSecretKey(int length) {
    final random = Random.secure();
    return List.generate(
      length,
      (_) => _base62[random.nextInt(_base62.length)],
    ).join();
  }

  static String _aesCbcBase64(String text, String keyStr) {
    final key = enc.Key.fromUtf8(keyStr);
    final iv = enc.IV.fromUtf8(_iv);
    final encrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));
    return encrypter.encrypt(text, iv: iv).base64;
  }

  static String _rsaEncryptHex(String reversedSecretKey) {
    final bytes = utf8.encode(reversedSecretKey);
    final hexStr = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final bi = BigInt.parse(hexStr, radix: 16);
    final encrypted = bi.modPow(_rsaExponent, _rsaModulus);
    return encrypted.toRadixString(16).padLeft(256, '0');
  }

  /// Encrypts a JSON payload for `/weapi/...` endpoints.
  static Map<String, String> weapi(Map<String, dynamic> data) {
    final text = jsonEncode(data);
    final secretKey = _randomSecretKey(16);
    final firstPass = _aesCbcBase64(text, _presetKey);
    final params = _aesCbcBase64(firstPass, secretKey);
    final reversedKey = secretKey.split('').reversed.join();
    final encSecKey = _rsaEncryptHex(reversedKey);
    return {
      'params': params,
      'encSecKey': encSecKey,
    };
  }

  /// Encrypts a payload for `/eapi/...` endpoints.
  static Map<String, String> eapi(String urlPath, Map<String, dynamic> data) {
    final text = jsonEncode(data);
    final message = 'nobody${urlPath}use${text}md5forencrypt';
    final digest = md5.convert(utf8.encode(message)).toString();
    final payload = '$urlPath-36cd479b6b5-$text-36cd479b6b5-$digest';

    final keyBytes = Uint8List.fromList(utf8.encode(_eapiKey));
    final cipher = pc.PaddedBlockCipherImpl(
      pc.PKCS7Padding(),
      pc.ECBBlockCipher(pc.AESEngine()),
    )..init(
        true,
        pc.PaddedBlockCipherParameters(pc.KeyParameter(keyBytes), null),
      );

    final encryptedBytes = cipher.process(Uint8List.fromList(utf8.encode(payload)));
    final hexParams = encryptedBytes
        .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join();
    return {'params': hexParams};
  }
}
