import 'dart:convert';

import 'package:FilERP/helpers/varsayilan_depo_helper.dart';
import 'package:FilERP/models/entities/cari/cari_dto_lite.dart';
import 'package:FilERP/services/rapor/liste_bakiye_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'permission_fixtures.dart';

void main() {
  const token = 'balance-test';
  const service = ListeBakiyeService();
  final customers = [
    CariDtoLite(Id: 1, Kod: 'CR-01'),
    CariDtoLite(Id: 2, Kod: 'CR-02'),
    CariDtoLite(Id: 3, Kod: 'CR-03'),
  ];

  http.Response response(List<Map<String, dynamic>> rows) =>
      http.Response(jsonEncode({'Data': rows}), 200);

  setUp(() {
    SharedPreferences.setMockInitialValues({'token_final': token});
    grantAdministratorFixture(token: token);
  });

  test('customer balance sums movements from all branches and owners',
      () async {
    final result = await http.runWithClient(
      () => service.customers(token, customers),
      () => MockClient((request) async {
        expect(request.url.path, endsWith('/VW_Carihareket/Filter'));
        expect(jsonDecode(request.body), isEmpty);
        return response([
          {'Cariid': 1, 'Subeid': 0, 'Borctutar': 520, 'Kayityapankulid': 4},
          {'Cariid': 1, 'Subeid': 2, 'Alacaktutar': 120, 'Kayityapankulid': 8},
          {'Carikod': ' cr-02 ', 'Alacaktutar': 90},
          {'Cariid': 3, 'Borctutar': 38, 'Alacaktutar': 38},
          {'Cariid': 99, 'Borctutar': 1000},
        ]);
      }),
    );
    expect(result?.values, {1: 400, 2: -90, 3: 0});
  });

  test('stock quantities use the selected depot or sum the active branch',
      () async {
    const rows = [
      {'Stokid': 7, 'subeid': 1, 'Depoid': 11, 'Olcubr': 'kg', 'Bakiye': 12.5},
      {'Stokid': 7, 'subeid': 1, 'Depoid': 22, 'Olcubr': 'kg', 'Bakiye': 5},
      {'Stokid': 7, 'subeid': 1, 'Depoid': 22, 'Olcubr': 'Paket', 'Bakiye': 2},
      {'Stokid': 7, 'subeid': 2, 'Depoid': 11, 'Olcubr': 'kg', 'Bakiye': 99},
    ];
    await http.runWithClient(() async {
      await VarsayilanDepoHelper.setSecilenId(11);
      expect((await service.stocks(token))?.values, {
        7: {'kg': 12.5}
      });
      await VarsayilanDepoHelper.setSecilenId(null);
      expect((await service.stocks(token))?.values, {
        7: {'kg': 17.5, 'Paket': 2}
      });
    },
        () => MockClient((request) async {
              expect(request.url.path,
                  endsWith('/VW_Stokbakiyesubedepo/BySubeid/1'));
              return response(rows);
            }));
  });
}
