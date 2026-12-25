import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/helpers/response.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/services/ebelge/ebelge_service.dart';
import 'package:FilERP/services/ebelge/portal_service.dart';

import 'permission_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const id = '71a29435-b51f-41b8-b396-529c4a50493d';
  const success = {
    'Data': {'Succeed': true, 'OutcomeUnknown': false}
  };

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    grantAdministratorFixture(token: 'fake-token');
  });
  tearDown(() => ApiConfig.setServer(ServerType.canli, save: false));

  for (final document in PortalDocument.values) {
    final invoice = document == PortalDocument.invoice;
    final action = invoice ? 'send-invoice' : 'send-waybill';
    final controller = invoice ? 'Fatura' : 'Irsaliye';

    Future<void> send() => EBelgeService().send(
          token: 'fake-token',
          id: id,
          companyId: 7,
          document: document,
        );

    for (final environment in ServerType.values) {
      test('$action sends only the ID and bearer in ${environment.name}',
          () async {
        await ApiConfig.setServer(environment, save: false);
        grantAdministratorFixture(token: 'fake-token');
        final requests = <http.Request>[];
        await http.runWithClient(
            send,
            () => MockClient((request) async {
                  requests.add(request);
                  return http.Response(jsonEncode(success), 200);
                }));

        final request = requests.single;
        expect(request.method, 'POST');
        expect(
            request.url.toString(), '${ApiConfig.baseUrl}/EBelge/$action/$id');
        expect(request.headers['authorization'], 'Bearer fake-token');
        expect(
            request.headers.keys.where((key) => key.startsWith('entegrator')),
            isEmpty);
        expect(request.body, isEmpty);
      });
    }

    test('$action requires the document module before contacting ERP',
        () async {
      AuthorizationSession.instance.activate([],
          branch: 1,
          company: 7,
          environment: ApiConfig.serverType.name,
          account: 'fixture:denied');
      await http.runWithClient(
        () => expectLater(send(), throwsA(isA<YetkiHatasi>())),
        () => MockClient((_) async => throw StateError('Unexpected request')),
      );
    });

    test('$action preserves the previous pending marker', () async {
      final key = 'ebelge_send:${ApiConfig.eBelgeBaseUrl}:7:$controller:$id';
      SharedPreferences.setMockInitialValues({key: 'pending'});
      await http.runWithClient(
        () => expectLater(send(), throwsA(isA<EBelgeUncertain>())),
        () => MockClient((_) async => throw StateError('Unexpected request')),
      );
    });

    for (final status in [400, 401, 403, 404]) {
      test('$action allows retry after a definite HTTP $status rejection',
          () async {
        var requests = 0;
        await http.runWithClient(() async {
          await expectLater(
              send(),
              status == 401 || status == 403
                  ? throwsA(isA<YetkiHatasi>())
                  : throwsA(predicate((error) =>
                      error.toString().contains('Belge reddedildi'))));
          await send();
        },
            () => MockClient((_) async {
                  requests++;
                  return requests == 1
                      ? http.Response(
                          jsonEncode({
                            'Errors': ['Belge reddedildi']
                          }),
                          status)
                      : http.Response(jsonEncode(success), 200);
                }));
        expect(requests, 2);
      });
    }

    for (final outcome in [
      'network',
      'conflict',
      'server',
      'invalid',
      'success'
    ]) {
      test('$action prevents repeat after $outcome', () async {
        var requests = 0;
        await http.runWithClient(() async {
          if (outcome == 'success') {
            await send();
          } else {
            await expectLater(send(), throwsA(isA<EBelgeUncertain>()));
          }
          await expectLater(send(), throwsA(isA<EBelgeUncertain>()));
        },
            () => MockClient((_) async {
                  requests++;
                  switch (outcome) {
                    case 'network':
                      throw http.ClientException('Disconnected');
                    case 'conflict':
                      return http.Response(
                          '{"Data":{"OutcomeUnknown":true}}', 409);
                    case 'server':
                      return http.Response('{}', 500);
                    case 'invalid':
                      return http.Response('{}', 200);
                    default:
                      return http.Response(jsonEncode(success), 200);
                  }
                }));
        expect(requests, 1);
      });
    }
  }
}
