import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:grimoire_vault/grimoire_vault.dart';
import 'package:grimoire_vault/src/crypto/recovery_key.dart';

const _passphrase = 'moss-lantern-owl-river';

NoteDocument _note({String title = 'Secret title', int revision = 0}) =>
    NoteDocument(
      id: newBlobId(),
      title: title,
      blocks: [RichTextBlock(id: 'b1', text: 'Žižek at 7, call Ana')],
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      revision: revision,
    );

VaultKeysDto _change(VaultKeysDto keys, Map<String, Object?> changes) =>
    VaultKeysDto.fromJson({...keys.toJson(), ...changes});

EncryptedBlobEnvelope _swap(
  EncryptedBlobEnvelope blob,
  Map<String, Object?> changes,
) => EncryptedBlobEnvelope.fromJson({...blob.toJson(), ...changes});

String _flipLastBit(String text) {
  final bytes = base64Decode(text);
  bytes[bytes.length - 1] ^= 1;
  return base64Encode(bytes);
}

void main() {
  late NewVaultKeys vault;
  setUpAll(() async => vault = await VaultKey.create(_passphrase));

  test('a recovery key is easy to write down, and to type in again', () {
    final bytes = Uint8List.fromList(List.generate(20, (i) => i * 13 % 256));
    final text = formatRecoveryKey(bytes);
    expect(text, matches(RegExp(r'^([0-9A-HJKMNP-TV-Z]{4}-){7}\S{4}$')));
    for (final typed in [
      text,
      text.toLowerCase().replaceAll('-', ' '),
      ' ${text.replaceAll('0', 'o').replaceAll('1', 'l')}\n',
    ]) {
      expect(parseRecoveryKey(typed), bytes, reason: typed);
    }
    for (final wrong in ['', text.substring(1), '${text}0', 'U$text']) {
      expect(parseRecoveryKey(wrong), isNull, reason: wrong);
    }
    expect(parseRecoveryKey(text.replaceRange(0, 1, 'U')), isNull);
    expect(parseRecoveryKey(formatRecoveryKey(List.filled(20, 255))), [
      for (var i = 0; i < 20; i++) 255,
    ]);
  });

  test('the passphrase and the recovery key open the same vault', () async {
    final sealed = await vault.key.sealNote(_note(), revision: 0);
    for (final key in [
      await VaultKey.openWithPassphrase(vault.keys, _passphrase),
      await VaultKey.openWithRecoveryKey(vault.keys, vault.recoveryKey),
    ]) {
      expect((await key!.openNote(sealed))?.title, 'Secret title');
    }
    expect(
      await VaultKey.openWithPassphrase(vault.keys, '$_passphrase '),
      isNull,
    );
    expect(
      await VaultKey.openWithRecoveryKey(
        vault.keys,
        formatRecoveryKey(Uint8List(20)),
      ),
      isNull,
    );
    expect(await VaultKey.openWithRecoveryKey(vault.keys, 'lost it'), isNull);
  });

  test('nothing the server gets shows the note or a secret', () async {
    final sealed = await vault.key.sealNote(_note(), revision: 0);
    final sent = jsonEncode([vault.keys.toJson(), sealed.toJson()]);
    final bytes = latin1.decode(base64Decode(sealed.ciphertextBase64));
    // A short word, such as only the name, can be in random letters by chance.
    for (final secret in [
      _passphrase,
      vault.recoveryKey,
      'Secret title',
      'at 7, call Ana',
    ]) {
      expect(sent, isNot(contains(secret)));
      expect(bytes, isNot(contains(secret)));
    }
  });

  test('two vaults with one passphrase share nothing', () async {
    final other = await VaultKey.create(_passphrase);
    expect(other.keys.vaultId, isNot(vault.keys.vaultId));
    expect(other.keys.saltBase64, isNot(vault.keys.saltBase64));
    expect(other.recoveryKey, isNot(vault.recoveryKey));
    final sealed = await vault.key.sealNote(_note(), revision: 0);
    expect(await other.key.openNote(sealed), isNull);
    // Also not if the server claims that it belongs there.
    expect(
      await other.key.openNote(_swap(sealed, {'vaultId': other.keys.vaultId})),
      isNull,
    );
  });

  test('keys that somebody changed do not open', () async {
    final other = newBlobId();
    for (final changed in [
      _change(vault.keys, {'vaultId': other}),
      _change(vault.keys, {'keyVersion': 2}),
      _change(vault.keys, {
        'passphraseKey': vault.keys.recoveryKey.toJson(),
        'recoveryKey': vault.keys.passphraseKey.toJson(),
      }),
    ]) {
      expect(await VaultKey.openWithPassphrase(changed, _passphrase), isNull);
      expect(
        await VaultKey.openWithRecoveryKey(changed, vault.recoveryKey),
        isNull,
      );
    }
    for (final changed in [
      _change(vault.keys, {'iterations': 1}),
      _change(vault.keys, {'saltBase64': _flipLastBit(vault.keys.saltBase64)}),
    ]) {
      expect(await VaultKey.openWithPassphrase(changed, _passphrase), isNull);
    }
  });

  test('a note opens only as what it was sealed as', () async {
    final note = _note();
    final sealed = await vault.key.sealNote(note, revision: 4);
    final opened = await vault.key.openNote(sealed);
    expect(opened?.revision, 4);
    expect(opened?.blocks, note.blocks);
    for (final change in <String, Object?>{
      'blobId': newBlobId(),
      'revision': 5,
      'keyVersion': 2,
      'vaultId': newBlobId(),
      'ciphertextBase64': _flipLastBit(sealed.ciphertextBase64),
      'nonceBase64': _flipLastBit(sealed.nonceBase64),
    }.entries) {
      expect(
        await vault.key.openNote(_swap(sealed, {change.key: change.value})),
        isNull,
        reason: change.key,
      );
    }
    // The time is not sealed: the server sets it, and it decides nothing.
    final later = _swap(sealed, {'updatedAt': '2030-01-01T00:00:00.000Z'});
    expect((await vault.key.openNote(later))?.updatedAt, note.updatedAt);
  });

  test('the same note is sealed differently every time', () async {
    final note = _note();
    final first = await vault.key.sealNote(note, revision: 0);
    final second = await vault.key.sealNote(note, revision: 0);
    expect(first.nonceBase64, isNot(second.nonceBase64));
    expect(first.ciphertextBase64, isNot(second.ciphertextBase64));
  });

  test('a new passphrase ends the old one, and keeps the rest', () async {
    final sealed = await vault.key.sealNote(_note(), revision: 0);
    final next = await vault.key.withPassphrase(vault.keys, 'another-owl-52');
    expect(next.revision, vault.keys.revision + 1);
    expect(next.keyVersion, vault.keys.keyVersion);
    expect(await VaultKey.openWithPassphrase(next, _passphrase), isNull);
    for (final key in [
      await VaultKey.openWithPassphrase(next, 'another-owl-52'),
      await VaultKey.openWithRecoveryKey(next, vault.recoveryKey),
    ]) {
      expect((await key!.openNote(sealed))?.title, 'Secret title');
    }
  });

  test('a new recovery key ends the old one', () async {
    final next = await vault.key.withNewRecoveryKey(vault.keys, _passphrase);
    expect(
      await VaultKey.openWithRecoveryKey(next.keys, vault.recoveryKey),
      isNull,
    );
    expect(
      await VaultKey.openWithRecoveryKey(next.keys, next.recoveryKey),
      isNotNull,
    );
    expect(
      await VaultKey.openWithPassphrase(next.keys, _passphrase),
      isNotNull,
    );
  });

  test('a forgotten key opens and seals nothing', () async {
    final sealed = await vault.key.sealNote(_note(), revision: 0);
    final key = await VaultKey.openWithPassphrase(vault.keys, _passphrase);
    key!.destroy();
    await expectLater(key.openNote(sealed), throwsStateError);
    await expectLater(key.sealNote(_note(), revision: 0), throwsStateError);
  });

  test('a key that is forgotten during a change of the passphrase is not '
      'replaced by zeros', () async {
    for (final change in [
      (VaultKey key) => key.withPassphrase(vault.keys, 'another-owl-52'),
      (VaultKey key) => key.withNewRecoveryKey(vault.keys, _passphrase),
    ]) {
      final key = await VaultKey.openWithPassphrase(vault.keys, _passphrase);
      final result = expectLater(change(key!), throwsStateError);
      key.destroy();
      await result;
    }
  });
}
