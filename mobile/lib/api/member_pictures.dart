import 'dart:typed_data';

import 'api_client.dart';
import 'models.dart';

/// Pictures already loaded, by digest. A digest names exactly one picture, so a changed picture is fetched again and an
/// unchanged one never is. Only the most recent [_keep] are kept.
final _pictures = <String, Future<Uint8List?>>{};
const _keep = 200;

/// The member's picture, or null when they have none. Call only for a member with a [Member.photoDigest].
Future<Uint8List?> memberPicture(ApiClient api, String communityId, Member member) {
  final digest = member.photoDigest!;
  final cached = _pictures.remove(digest);
  if (cached != null) return _pictures[digest] = cached;
  final loading = api.memberPhoto(communityId, member.accountId).catchError((Object _) {
    // A picture that failed to load is tried again next time; initials stand in until then.
    _pictures.remove(digest);
    return null;
  });
  _pictures[digest] = loading;
  while (_pictures.length > _keep) {
    _pictures.remove(_pictures.keys.first);
  }
  return loading;
}

/// Forgets every loaded picture, on sign-out and in tests.
void clearMemberPictures() => _pictures.clear();
