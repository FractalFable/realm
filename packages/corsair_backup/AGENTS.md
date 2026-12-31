# packages/corsair_backup

- **Purpose**: Saves what a Corsair player has on this device to a file, and brings it back.
- **Allowed deps**: `corsair_art`, `flutter_bloc`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`.
- **Public API**: `lib/corsair_backup.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_backup`.
- **Invariants**: Restoring only adds what is missing: it never changes or removes what is on the device. The names of parts and the format of the file never change, or old backups are lost. A file can have anything in it, so nothing in it may stop the app. Never import other `corsair_<feature>` packages: the app makes a `BackupPart` for each (`apps/corsair/lib/src/backup_parts.dart`).
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
