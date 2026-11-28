// Bağımsız QA test vektörleri (28.11.2026).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kisisel_motoru/src/core.dart';

void main() {
  test('CRC-32 standart denetim değeri', () {
    expect(crc32(utf8.encode('123456789')), 0xCBF43926);
    expect(crc32(const []), 0);
  });

  test('saklı ZIP: yapı ve UTF-8 ad (Python zipfile ile doğrulandı)', () {
    final z = storedZip([('icon_ş.png', utf8.encode('merhaba'))]);
    expect(z.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
    // Son kayıt: merkezi dizin sonu, 1 dosya.
    final end = z.length - 22;
    expect(z.sublist(end, end + 4), [0x50, 0x4B, 0x05, 0x06]);
    expect(z[end + 10], 1);
    expect(utf8.decode(z.sublist(30, 30 + utf8.encode('icon_ş.png').length)), 'icon_ş.png');
  });
}
