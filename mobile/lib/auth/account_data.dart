import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Encrypted storage for rows this phone keeps for one signed-in account, such as the request key of an SOS that is not
/// recorded yet. Android encrypts them with Keystore keys; iOS keeps them in the Keychain on this device only.
///
/// Every such row uses this storage and a key of the form `groupify.<store>.<version>.<accountId>.…`, so deactivation, a
/// deletion request or a revoked session removes all of them for that account in one pass.
const accountDataStorage = FlutterSecureStorage(iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device));

/// Deletes every row kept for [accountId]. Rows of other accounts and the session itself stay.
Future<void> clearAccountData(String accountId, [FlutterSecureStorage storage = accountDataStorage]) async {
  final keys = (await storage.readAll()).keys.where((key) => key.startsWith('groupify.') && key.contains('.$accountId')).toList();
  for (final key in keys) {
    await storage.delete(key: key);
  }
}
