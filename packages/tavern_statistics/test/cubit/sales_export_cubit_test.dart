import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_statistics/src/cubit/sales_export_cubit.dart';
import 'package:tavern_statistics/src/files/accountant_files.dart';
import 'package:tavern_statistics/tavern_statistics.dart';

import '../sample_statistics.dart';

void main() {
  late FakeStatisticsRepository repository;
  late List<String> saved;
  late bool canSave;
  late int refusals;
  setUp(() {
    repository = FakeStatisticsRepository()
      ..export = sampleExport()
      ..cashReports = sampleReports();
    saved = [];
    canSave = true;
    refusals = 0;
  });
  final files = AccountantFiles(
    strings: .en,
    period: SalesPeriod(.week, DateTime.utc(2026, 12, 28)),
    today: DateTime.utc(2026, 12, 30),
  );
  SalesExportCubit build() => SalesExportCubit(
    repository,
    save: ({required name, required text, required type}) {
      saved.add(name);
      return canSave;
    },
    onRefused: () => refusals++,
  );

  blocTest<SalesExportCubit, SalesExportState>(
    'saves each kind of file, for the days of the period',
    build: build,
    act: (cubit) async {
      for (final kind in ExportKind.values) {
        await cubit.download(kind, files);
      }
    },
    expect: () => [
      for (final kind in ExportKind.values) ...[
        ExportLoading(kind),
        ExportSaved(files.nameOf(kind)),
      ],
    ],
    verify: (_) {
      expect(saved, ExportKind.values.map(files.nameOf));
      expect(repository.requests, hasLength(3));
      expect(repository.requests.last, [
        for (final start in files.period.dayStarts) start.toUtc(),
      ]);
    },
  );

  blocTest<SalesExportCubit, SalesExportState>(
    'fails, can try again, and says when the device takes no file',
    setUp: () {
      canSave = false;
      repository.exportErrors.add(offline);
    },
    build: build,
    act: (cubit) async {
      await cubit.download(.items, files);
      await cubit.download(.items, files);
    },
    expect: () => [
      const ExportLoading(.items),
      ExportFailure(offline),
      const ExportLoading(.items),
      const ExportNotSaved(),
    ],
  );

  test('one file at a time, and none after it was closed', () async {
    final slow = Completer<void>();
    repository.delay = slow.future;
    final cubit = build();
    final first = cubit.download(.items, files);
    await cubit.download(.days, files);
    expect(repository.requests, hasLength(1));
    await cubit.close();
    slow.complete();
    await first;
    expect(saved, isEmpty);
  });

  test('says that this person is refused, also after it was closed', () async {
    repository.exportErrors.add(
      ApiError(code: .forbidden, message: 'No longer an admin.'),
    );
    final cubit = build();
    final download = cubit.download(.cashReports, files);
    await cubit.close();
    await download;
    expect(refusals, 1);
    expect(saved, isEmpty);
  });
}
