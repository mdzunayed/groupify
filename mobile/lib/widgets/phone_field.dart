import 'package:material_ui/material_ui.dart';

import '../auth/phone.dart';
import '../theme.dart';

/// A country code picker beside the phone number field, as on the log in design (03).
class PhoneField extends StatelessWidget {
  const PhoneField({super.key, required this.country, required this.onCountry, required this.controller, this.enabled = true,
    this.onSubmitted, this.autofocus = false});
  final PhoneCountry country;
  final ValueChanged<PhoneCountry> onCountry;
  final TextEditingController controller;
  final bool enabled;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 112, child: DropdownButtonFormField<PhoneCountry>(
        initialValue: country, isExpanded: true,
        decoration: const InputDecoration(labelText: 'Code'),
        onChanged: enabled ? (value) { if (value != null) onCountry(value); } : null,
        selectedItemBuilder: (_) => [for (final option in phoneCountries) Text(option.code, style: AppText.body)],
        items: [for (final option in phoneCountries)
          DropdownMenuItem(value: option, child: Text('${option.code}  ${option.name}', overflow: TextOverflow.ellipsis))],
      )),
      const SizedBox(width: Space.md),
      Expanded(child: TextField(controller: controller, enabled: enabled, autofocus: autofocus, keyboardType: TextInputType.phone,
        autofillHints: const [AutofillHints.telephoneNumberNational], onSubmitted: onSubmitted,
        decoration: InputDecoration(labelText: 'Phone number', hintText: country.example))),
    ]);
  }
}
