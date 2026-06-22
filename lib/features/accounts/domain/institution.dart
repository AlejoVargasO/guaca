import 'package:flutter/material.dart';

/// Naturaleza de la institución, para agrupar en la UI.
enum InstitutionType { banco, neobanco, billetera }

/// Una institución financiera del catálogo colombiano.
///
/// En la base de datos solo guardamos el `code`; el resto (nombre, color) es
/// dato de presentación que vive aquí.
class Institution {
  final String code;
  final String name;
  final InstitutionType type;
  final Color color;

  const Institution({
    required this.code,
    required this.name,
    required this.type,
    required this.color,
  });
}

/// Catálogo de instituciones colombianas más usadas. El usuario elige una al
/// crear una cuenta.
const List<Institution> kColombianInstitutions = [
  Institution(code: 'bancolombia', name: 'Bancolombia', type: InstitutionType.banco, color: Color(0xFFFDDA24)),
  Institution(code: 'davivienda', name: 'Davivienda', type: InstitutionType.banco, color: Color(0xFFED1C27)),
  Institution(code: 'bbva', name: 'BBVA', type: InstitutionType.banco, color: Color(0xFF004481)),
  Institution(code: 'bogota', name: 'Banco de Bogotá', type: InstitutionType.banco, color: Color(0xFF00377B)),
  Institution(code: 'occidente', name: 'Banco de Occidente', type: InstitutionType.banco, color: Color(0xFF00662E)),
  Institution(code: 'nu', name: 'Nu', type: InstitutionType.neobanco, color: Color(0xFF820AD1)),
  Institution(code: 'lulo', name: 'Lulo Bank', type: InstitutionType.neobanco, color: Color(0xFFFF6A13)),
  Institution(code: 'nequi', name: 'Nequi', type: InstitutionType.billetera, color: Color(0xFF210049)),
  Institution(code: 'daviplata', name: 'Daviplata', type: InstitutionType.billetera, color: Color(0xFFE1261C)),
  Institution(code: 'movii', name: 'MOVii', type: InstitutionType.billetera, color: Color(0xFFE6007E)),
];

/// Busca una institución por su código. Devuelve null si no existe.
Institution? institutionByCode(String? code) {
  if (code == null) return null;
  for (final institution in kColombianInstitutions) {
    if (institution.code == code) return institution;
  }
  return null;
}
