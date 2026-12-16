import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/settings_screen.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const digest = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

/// A real 1×1 PNG, so the avatar can decode it.
final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

/// The start of a JPEG file, long enough for the format check.
final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, ...List<int>.filled(60, 7)]);

http.Response json(Object body, [int status = 200, Map<String, String> headers = const {}]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', ...headers});

const profile = {'displayName': 'Zunayed Ahmed', 'riderType': 'motorcycle', 'vehicleDescription': null};

/// The profile and picture routes, with the picture the server would keep.
class PhotoServer {
  PhotoServer({this.hasProfile = true});
  final bool hasProfile;
  Uint8List? stored;
  final requests = <http.Request>[];

  ApiClient api() => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    requests.add(request);
    switch ((request.method, request.url.path)) {
      case ('POST', '/v1/accounts/bootstrap'):
        return json({'accountId': '33333333-3333-4333-8333-333333333333'});
      case ('GET', '/v1/me/profile'):
        return hasProfile ? json(profile, 200, {'etag': '"profile-1"'}) : json({'statusCode': 404}, 404);
      case ('GET', '/v1/me/profile/photo'):
        final picture = stored;
        return picture == null ? json({'statusCode': 404}, 404)
            : http.Response.bytes(picture, 200, headers: {'content-type': 'image/png', 'cache-control': 'no-store'});
      case ('PUT', '/v1/me/profile/photo'):
        // The server keeps a cleaned PNG copy, whatever was sent.
        stored = png;
        return json({'updated': true, 'digest': digest});
      case ('DELETE', '/v1/me/profile/photo'):
        stored = null;
        return http.Response('', 204);
    }
    return json({'statusCode': 404}, 404);
  }));
}

Future<void> openSettings(WidgetTester tester, PhotoServer server, PhotoPicker pick) async {
  await tester.binding.setSurfaceSize(const Size(430, 932));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: server.api()), child: MaterialApp(theme: buildTheme(),
    home: SettingsScreen(pickPhoto: pick))));
  await tester.pumpAndSettle();
}

void main() {
  test('a picture is sent as its own image type, without a charset, and the answer is checked', () async {
    final server = PhotoServer();
    final api = server.api();
    await api.saveProfilePhoto(jpeg);
    final put = server.requests.single;
    expect(put.headers['Content-Type'], 'image/jpeg');
    expect(put.bodyBytes, jpeg);
    expect(put.headers['Authorization'], 'Bearer token');

    await api.saveProfilePhoto(Uint8List.fromList([...png, ...List<int>.filled(8, 0)]));
    expect(server.requests.last.headers['Content-Type'], 'image/png');

    final gif = Uint8List.fromList([...ascii.encode('GIF89a'), ...List<int>.filled(20, 0)]);
    await expectLater(api.saveProfilePhoto(gif), throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiFailure.invalid)));
    await expectLater(api.saveProfilePhoto(Uint8List.fromList([...jpeg, ...List<int>.filled(maxPhotoBytes, 0)])),
      throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiFailure.invalid)));
    expect(server.requests, hasLength(2), reason: 'nothing is sent for a picture the server would refuse');

    await api.removeProfilePhoto();
    expect(server.requests.last.method, 'DELETE');
    expect(server.requests.last.bodyBytes, isEmpty);

    final odd = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token',
      client: MockClient((_) async => json({'updated': true, 'digest': 'not-a-digest'})));
    await expectLater(odd.saveProfilePhoto(jpeg), throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiFailure.protocol)));
  });

  testWidgets('adds, changes and removes the profile picture from Settings', (tester) async {
    final server = PhotoServer();
    var picks = 0;
    await openSettings(tester, server, () async { picks++; return jpeg; });
    expect(find.text('Add picture'), findsOneWidget);
    expect(find.text('JPEG or PNG, up to 3 MB. It is cropped to a square from the centre.'), findsOneWidget);

    await tester.tap(find.text('Add picture'));
    await tester.pumpAndSettle();
    expect(picks, 1);
    expect(server.requests.where((r) => r.method == 'PUT').single.headers['Content-Type'], 'image/jpeg');
    expect(find.text('Picture saved'), findsOneWidget);
    expect(find.text('Change picture'), findsOneWidget);
    expect((tester.widget<CircleAvatar>(find.byType(CircleAvatar)).foregroundImage! as MemoryImage).bytes, png,
      reason: "the server's cropped copy is shown");

    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove your profile picture?'), findsOneWidget);
    expect(server.requests.where((r) => r.method == 'DELETE'), isEmpty, reason: 'nothing is removed before the confirmation');
    await tester.tap(find.widgetWithText(TextButton, 'Remove').last);
    await tester.pumpAndSettle();
    expect(server.requests.where((r) => r.method == 'DELETE'), hasLength(1));
    expect(find.text('Picture removed'), findsOneWidget);
    expect(find.text('Add picture'), findsOneWidget);
    expect(tester.widget<CircleAvatar>(find.byType(CircleAvatar)).foregroundImage, isNull);
  });

  testWidgets('refuses other formats before sending, and needs saved rider details first', (tester) async {
    final server = PhotoServer();
    await openSettings(tester, server, () async => Uint8List.fromList([...ascii.encode('GIF89a'), ...List<int>.filled(20, 0)]));
    await tester.tap(find.text('Add picture'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a JPEG or PNG picture under 3 MB.'), findsOneWidget);
    expect(server.requests.where((r) => r.method == 'PUT'), isEmpty);

    // Cancelling the picker changes nothing.
    await tester.pumpWidget(const SizedBox());
    await openSettings(tester, server, () async => null);
    await tester.tap(find.text('Add picture'));
    await tester.pumpAndSettle();
    expect(server.requests.where((r) => r.method == 'PUT'), isEmpty);
    expect(find.text('Add picture'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    final fresh = PhotoServer(hasProfile: false);
    await openSettings(tester, fresh, () async => jpeg);
    expect(find.text('Save your rider details first, then add a picture.'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(find.ancestor(of: find.text('Add picture'), matching: find.byWidgetPredicate((w) => w is OutlinedButton)))
      .onPressed, isNull);
  });
}
