import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;

import 'vault_repository.dart';

/// Registers the routes for one's own vault, for everyone who is signed in.
void registerVaultEndpoints(
  RelicApp app,
  VaultRepository vaults,
  AuthService auth,
) {
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handleAs(
      getVault,
      anyone,
      (_, current, _) async =>
          Ok(VaultStatusDto(await vaults.findKeys(current.details.accountId))),
    )
    ..handleAs(
      saveVaultKeys,
      anyone,
      (_, current, keys) => vaults.saveKeys(current.details.accountId, keys),
      maxBodyBytes: 4 * 1024,
    )
    ..handleAs(
      listBlobs,
      anyone,
      (_, current, body) async => Ok(
        await vaults.listBlobs(current.details.accountId, after: body.after),
      ),
      maxBodyBytes: 1024,
    )
    ..handleAs(
      saveBlob,
      anyone,
      (_, current, blob) => vaults.save(current.details.accountId, blob),
      // Base64 takes a third more, and the rest of the envelope is short.
      maxBodyBytes: maxBlobBytes * 4 ~/ 3 + 4 * 1024,
    )
    ..handleAs(
      deleteBlob,
      anyone,
      (_, current, body) => vaults.delete(current.details.accountId, body),
      maxBodyBytes: 1024,
    )
    ..handleAs(
      listVersions,
      anyone,
      (_, current, body) async =>
          Ok(await vaults.listVersions(current.details.accountId, body.blobId)),
      maxBodyBytes: 1024,
    )
    ..handleAs(
      getVersion,
      anyone,
      (_, current, body) => vaults.findVersion(current.details.accountId, body),
      maxBodyBytes: 1024,
    )
    ..handleAs(
      keepVersion,
      anyone,
      (_, current, body) => vaults.keepVersion(current.details.accountId, body),
      maxBodyBytes: 1024,
    );
}
