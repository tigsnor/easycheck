import 'dart:convert';

import 'package:easycheck/features/cloud/account_templates.dart';
import 'package:easycheck/features/cloud/plate_cloud_client.dart';
import 'package:easycheck/features/plates/templates/data/plate_template_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  String? userId;
  bool expire = false;
  PlateCloudClient makeClient([String url = 'https://project.example']) {
    final client = PlateCloudClient(url, 'sb_publishable_test',
        transport: MockClient((request) async {
      if (request.url.path == '/auth/v1/token') {
        return http.Response(
            jsonEncode({
              'access_token': 'access',
              'refresh_token': 'refresh',
              if (userId != null) 'user': {'id': userId}
            }),
            200);
      }
      if (expire) {
        expire = false;
        return http.Response('{}', 401);
      }
      return http.Response('[]', 200);
    }));
    addTearDown(client.dispose);
    return client;
  }

  test('templates follow project and server user, not the login spelling',
      () async {
    final client = makeClient();
    userId = 'a';
    await client.signIn('first@example.org', 'test');
    final first = client.templateScope;
    expect(first, matches(RegExp('^[a-f0-9]{64}\$')));
    final previous = AccountTemplates.forSession(client, publicDevice: false);
    expect(previous, isA<AccountTemplates>());
    await client.signOut();
    expect(client.templateScope, isNull);
    userId = 'b';
    await client.signIn('first@example.org', 'test');
    expect(client.templateScope, isNot(first));
    await expectLater(previous.loadTemplates(), throwsStateError);
    await expectLater(previous.deleteTemplate('id'), throwsStateError);
    userId = 'a';
    await client.signIn('new@example.org', 'test');
    expect(client.templateScope, first);
    await expectLater(previous.loadTemplates(), throwsStateError);
    final other = makeClient('https://other.example');
    await other.signIn('first@example.org', 'test');
    expect(other.templateScope, isNot(first));
  });

  test('public device and missing identity never use the local collection',
      () async {
    final client = makeClient();
    userId = 'a';
    await client.signIn('a@example.org', 'test');
    final shared = AccountTemplates.forSession(client, publicDevice: true);
    expect(shared, isA<BuiltInTemplatesOnly>());
    expect(await shared.loadTemplates(), isEmpty);
    await expectLater(shared.deleteTemplate('id'), throwsStateError);
    userId = null;
    await client.signIn('b@example.org', 'test');
    expect(client.templateScope, isNull);
    expect(AccountTemplates.forSession(client, publicDevice: false),
        isA<BuiltInTemplatesOnly>());
  });

  test('a refresh cannot switch account stores within an active editor',
      () async {
    final client = makeClient();
    userId = 'a';
    await client.signIn('a@example.org', 'test');
    final scope = client.templateScope;
    userId = null;
    expire = true;
    await client.experiments();
    expect(client.templateScope, scope);
    userId = 'b';
    expire = true;
    await expectLater(client.experiments(), throwsA(isA<CloudFailure>()));
    expect(client.signedIn, isFalse);
    expect(client.templateScope, isNull);
  });
}
