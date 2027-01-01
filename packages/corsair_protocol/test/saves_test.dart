import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('saves round trip', () {
    const info = SaveInfoDto(name: 'voyage', revision: 3, format: 1, size: 9);
    const gone = SaveInfoDto(name: 'arena', revision: 4, format: 2, size: null);
    expect(putSave.decodeResponse(putSave.encodeResponse(info)), info);
    expect(
      listSaves
          .decodeResponse(
            listSaves.encodeResponse(ListSavesResponse(saves: [info, gone])),
          )
          .saves,
      [info, gone],
    );

    for (final data in ['{"a":1}', null]) {
      final put = PutSaveRequest(name: 'a', base: 2, format: 1, data: data);
      expect(putSave.decodeRequest(putSave.encodeRequest(put)), put);
      final save = SaveDto(name: 'a', revision: 3, format: 1, data: data);
      expect(
        getSaves
            .decodeResponse(
              getSaves.encodeResponse(GetSavesResponse(saves: [save])),
            )
            .saves,
        [save],
      );
    }
    expect(
      getSaves
          .decodeRequest(
            getSaves.encodeRequest(GetSavesRequest(names: const ['a', 'b'])),
          )
          .names,
      ['a', 'b'],
    );
  });
}
