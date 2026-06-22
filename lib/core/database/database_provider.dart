import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';

/// Provee la instancia **única** de la base de datos local a toda la app.
///
/// Riverpod la crea la primera vez que alguien la pide y la mantiene viva
/// mientras la app exista; `ref.onDispose` se asegura de cerrarla al final.
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
