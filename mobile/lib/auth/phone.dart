/// A country the phone field offers: Bangladesh first, then where riders in Bangladesh most often have numbers from.
class PhoneCountry {
  const PhoneCountry(this.name, this.code, this.example);
  final String name;

  /// The calling code with its +, such as +880.
  final String code;

  /// A sample national number for the field's hint.
  final String example;
}

const phoneCountries = [
  PhoneCountry('Bangladesh', '+880', '1712 345678'),
  PhoneCountry('India', '+91', '98123 45678'),
  PhoneCountry('Nepal', '+977', '981 2345678'),
  PhoneCountry('Malaysia', '+60', '12 345 6789'),
  PhoneCountry('Saudi Arabia', '+966', '50 123 4567'),
  PhoneCountry('United Arab Emirates', '+971', '50 123 4567'),
  PhoneCountry('United Kingdom', '+44', '7400 123456'),
  PhoneCountry('United States / Canada', '+1', '415 555 0123'),
];

/// The number in international (E.164) form, as the server takes it, or null when it cannot be one. Spaces, dashes,
/// dots and brackets are ignored, and so is the leading 0 riders type for a local number (01712 345678). A number typed
/// with its own + and country code keeps that country. Bangladesh numbers must be mobile numbers: 1, an operator digit
/// 3–9 and eight more digits.
String? internationalPhone(PhoneCountry country, String typed) {
  var digits = typed.replaceAll(RegExp(r'[\s\-.()]'), '');
  final String full;
  if (digits.startsWith('+')) {
    full = digits;
  } else {
    if (digits.startsWith('00')) return internationalPhone(country, '+${digits.substring(2)}');
    digits = digits.replaceFirst(RegExp(r'^0+'), '');
    full = '${country.code}$digits';
  }
  if (!RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(full)) return null;
  if (full.startsWith('+880') && !RegExp(r'^\+8801[3-9]\d{8}$').hasMatch(full)) return null;
  return full;
}

/// A number for reading: +880 1712-345678 for Bangladesh, otherwise the calling code and the rest.
String displayPhone(String phone) {
  final bangladesh = RegExp(r'^\+880(1\d{3})(\d{6})$').firstMatch(phone);
  if (bangladesh != null) return '+880 ${bangladesh[1]}-${bangladesh[2]}';
  for (final country in phoneCountries) {
    if (phone.startsWith(country.code)) return '${country.code} ${phone.substring(country.code.length)}';
  }
  return phone;
}
