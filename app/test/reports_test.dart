import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ljmr/src/core/format.dart';

void main() {
  test('validityOf returns correct tone colors for report bands', () {
    // Expired
    final Tone expiredTone = validityOf('2020-01-01');
    expect(expiredTone.label, 'Expired');
    expect(expiredTone.color, const Color(0xFFB42318));

    // Valid
    final Tone validTone = validityOf('2030-01-01');
    expect(validTone.label, 'Valid');
    expect(validTone.color, const Color(0xFF067647));

    // Unset
    final Tone unsetTone = validityOf(null);
    expect(unsetTone.label, 'Not on file');
  });
}

