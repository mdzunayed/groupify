import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/config.dart';

void main() {
  test('the API address must be HTTPS, or loopback HTTP in a debug or profile build', () {
    for (final host in ['127.0.0.1', 'localhost', '[::1]', '10.0.2.2']) {
      final value = 'http://$host:3000/api/';
      expect(checkedApiBaseUrl(value, allowLocalHttp: false), '', reason: value);
      expect(checkedApiBaseUrl(value, allowLocalHttp: true), 'http://$host:3000/api', reason: value);
    }
    for (final value in ['http://192.168.1.2:3000', 'http://10.0.2.3:3000', 'http://groupify.example:3000', 'http://127.0.0.1.evil.example:3000',
        'http://user:password@localhost:3000', 'http://localhost:3000?token=secret', 'http://localhost:3000#secret',
        'https://user@api.groupify.example', 'ftp://localhost:3000', 'not a URL', '', '   ']) {
      expect(checkedApiBaseUrl(value, allowLocalHttp: true), '', reason: value);
    }
    expect(checkedApiBaseUrl(' https://api.groupify.example/path/ ', allowLocalHttp: false), 'https://api.groupify.example/path');
    expect(checkedApiBaseUrl('https://api.groupify.example', allowLocalHttp: false), 'https://api.groupify.example');
  });

  test('a test build uses the local backend by default', () {
    expect(apiBaseUrl, 'http://127.0.0.1:3000');
  });
}
