/// Tables for Tavern admins: add, rename, and print their QR cards.
library;

export 'src/cubit/tables_cubit.dart';
export 'src/print/print_page.dart'
    if (dart.library.js_interop) 'src/print/print_page_web.dart';
export 'src/print/table_cards.dart';
export 'src/repositories/table_repository.dart';
