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

/// Catálogo de entidades financieras colombianas más usadas. El usuario elige
/// una al crear una cuenta. Para una no listada, elige "Otra entidad".
///
/// Solo se persiste el `code`; cambiar nombres/colores aquí no migra datos. No
/// cambies un `code` ya usado (rompería la asociación de cuentas existentes).
const List<Institution> kColombianInstitutions = [
  // --- Bancos tradicionales ---
  Institution(
    code: 'bancolombia',
    name: 'Bancolombia',
    type: InstitutionType.banco,
    color: Color(0xFFFDDA24),
  ),
  Institution(
    code: 'davivienda',
    name: 'Davivienda',
    type: InstitutionType.banco,
    color: Color(0xFFED1C27),
  ),
  Institution(
    code: 'bbva',
    name: 'BBVA',
    type: InstitutionType.banco,
    color: Color(0xFF004481),
  ),
  Institution(
    code: 'bogota',
    name: 'Banco de Bogotá',
    type: InstitutionType.banco,
    color: Color(0xFF00377B),
  ),
  Institution(
    code: 'occidente',
    name: 'Banco de Occidente',
    type: InstitutionType.banco,
    color: Color(0xFF00662E),
  ),
  Institution(
    code: 'popular',
    name: 'Banco Popular',
    type: InstitutionType.banco,
    color: Color(0xFF00A859),
  ),
  Institution(
    code: 'colpatria',
    name: 'Scotiabank Colpatria',
    type: InstitutionType.banco,
    color: Color(0xFFEC111A),
  ),
  Institution(
    code: 'cajasocial',
    name: 'Banco Caja Social',
    type: InstitutionType.banco,
    color: Color(0xFF005CA9),
  ),
  Institution(
    code: 'avvillas',
    name: 'Banco AV Villas',
    type: InstitutionType.banco,
    color: Color(0xFFED1C24),
  ),
  Institution(
    code: 'itau',
    name: 'Itaú',
    type: InstitutionType.banco,
    color: Color(0xFFFF6200),
  ),
  Institution(
    code: 'agrario',
    name: 'Banco Agrario',
    type: InstitutionType.banco,
    color: Color(0xFF006B3F),
  ),
  Institution(
    code: 'falabella',
    name: 'Banco Falabella',
    type: InstitutionType.banco,
    color: Color(0xFF77B800),
  ),
  Institution(
    code: 'pichincha',
    name: 'Banco Pichincha',
    type: InstitutionType.banco,
    color: Color(0xFFFFD100),
  ),
  Institution(
    code: 'gnb',
    name: 'Banco GNB Sudameris',
    type: InstitutionType.banco,
    color: Color(0xFF003DA5),
  ),
  Institution(
    code: 'serfinanza',
    name: 'Banco Serfinanza',
    type: InstitutionType.banco,
    color: Color(0xFFE2001A),
  ),
  Institution(
    code: 'bancoomeva',
    name: 'Bancoomeva',
    type: InstitutionType.banco,
    color: Color(0xFF8DC63F),
  ),
  Institution(
    code: 'bancow',
    name: 'Banco W',
    type: InstitutionType.banco,
    color: Color(0xFF003B71),
  ),
  Institution(
    code: 'bancamia',
    name: 'Bancamía',
    type: InstitutionType.banco,
    color: Color(0xFFE2001A),
  ),
  Institution(
    code: 'mundomujer',
    name: 'Banco Mundo Mujer',
    type: InstitutionType.banco,
    color: Color(0xFF7A1FA2),
  ),
  // --- Cooperativas y financieras ---
  Institution(
    code: 'confiar',
    name: 'Confiar',
    type: InstitutionType.banco,
    color: Color(0xFF00853F),
  ),
  Institution(
    code: 'cotrafa',
    name: 'Cotrafa',
    type: InstitutionType.banco,
    color: Color(0xFF0067B1),
  ),
  Institution(
    code: 'coltefinanciera',
    name: 'Coltefinanciera',
    type: InstitutionType.banco,
    color: Color(0xFF003DA5),
  ),
  Institution(
    code: 'finandina',
    name: 'Banco Finandina',
    type: InstitutionType.banco,
    color: Color(0xFFE2001A),
  ),
  // --- Neobancos ---
  Institution(
    code: 'nu',
    name: 'Nu',
    type: InstitutionType.neobanco,
    color: Color(0xFF820AD1),
  ),
  Institution(
    code: 'lulo',
    name: 'Lulo Bank',
    type: InstitutionType.neobanco,
    color: Color(0xFFFF6A13),
  ),
  Institution(
    code: 'ualachain',
    name: 'Ualá',
    type: InstitutionType.neobanco,
    color: Color(0xFF00BFA5),
  ),
  Institution(
    code: 'rappipay',
    name: 'RappiPay',
    type: InstitutionType.neobanco,
    color: Color(0xFFFF441F),
  ),
  // --- Billeteras digitales ---
  Institution(
    code: 'nequi',
    name: 'Nequi',
    type: InstitutionType.billetera,
    color: Color(0xFF210049),
  ),
  Institution(
    code: 'daviplata',
    name: 'Daviplata',
    type: InstitutionType.billetera,
    color: Color(0xFFE1261C),
  ),
  Institution(
    code: 'movii',
    name: 'MOVii',
    type: InstitutionType.billetera,
    color: Color(0xFFE6007E),
  ),
  Institution(
    code: 'dale',
    name: 'Dale!',
    type: InstitutionType.billetera,
    color: Color(0xFF00C2A8),
  ),
  Institution(
    code: 'powwi',
    name: 'Powwi',
    type: InstitutionType.billetera,
    color: Color(0xFF6A1B9A),
  ),
  Institution(
    code: 'tpaga',
    name: 'Tpaga',
    type: InstitutionType.billetera,
    color: Color(0xFF2962FF),
  ),
  // --- Comodín para una entidad no listada ---
  Institution(
    code: 'otra',
    name: 'Otra entidad',
    type: InstitutionType.banco,
    color: Color(0xFF607D8B),
  ),
];

/// Código comodín "Otra entidad". Dos cuentas con este código NO son del mismo
/// banco (pueden ser entidades distintas no listadas), así que la lógica del
/// 4×1000 lo trata como "desconocido": no aplica la exención de mismo banco.
const String kUnlistedInstitutionCode = 'otra';

/// Código de institución a efectos del 4×1000: el comodín "otra" se vuelve null
/// (desconocido), para no exentar como "mismo banco" dos entidades distintas.
String? gmfInstitutionOf(String? code) =>
    code == kUnlistedInstitutionCode ? null : code;

/// Busca una institución por su código. Devuelve null si no existe.
Institution? institutionByCode(String? code) {
  if (code == null) return null;
  for (final institution in kColombianInstitutions) {
    if (institution.code == code) return institution;
  }
  return null;
}
