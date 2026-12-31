import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../logic/amount.dart';

/// Kolom nominal yang menulis titik ribuan sendiri. Kosong berarti 0.
class RupiahField extends StatelessWidget {
  const RupiahField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.allowNegative = false,
  });

  final String label;
  final int value;
  final void Function(int) onChanged;
  final bool allowNegative;

  @override
  Widget build(BuildContext context) => TextFormField(
    initialValue: value == 0 ? '' : formatRupiah(value),
    keyboardType: TextInputType.numberWithOptions(signed: allowNegative),
    inputFormatters: [_RupiahFormatter(allowNegative: allowNegative)],
    decoration: InputDecoration(labelText: label, prefixText: 'Rp '),
    onChanged: (v) => onChanged(int.tryParse(v.replaceAll('.', '')) ?? 0),
  );
}

/// Menulis titik ribuan sambil user mengetik.
class _RupiahFormatter extends TextInputFormatter {
  _RupiahFormatter({required this.allowNegative});

  final bool allowNegative;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final minus = allowNegative && newValue.text.startsWith('-') ? '-' : '';
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 12) return oldValue;
    final text = minus + (digits.isEmpty ? '' : formatRupiah(int.parse(digits)));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
