// Generador del arte de marca de GUACA (ícono + splash), 100% programático y
// reproducible: dibuja el glifo con Canvas y lo exporta a PNG. Se corre a mano
// (NO forma parte de la suite normal, vive en tool/):
//
//   flutter test tool/generate_brand_assets_test.dart
//
// Produce en assets/icon/:
//   icon_full.png        1024×1024, fondo verde marca (para iOS y base)
//   icon_foreground.png  1024×1024, glifo sobre transparente (adaptive Android)
//   icon_monochrome.png  1024×1024, silueta blanca (themed icons Android 13+)
//   splash_logo.png      1152×1152, glifo para el splash (cabe en círculo Ø700)
//
// El glifo: una **guaca** (olla de barro donde se entierra el tesoro) con una
// moneda de oro asomando y un destello — geométrico, legible a 48px, con la
// paleta de AppColors (verde esmeralda #087443 + dorado #E8A33D).

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

const _green = Color(0xFF087443); // AppColors.brand
const _gold = Color(0xFFE8A33D); // AppColors.gold
const _goldDark = Color(0xFFC07E1A); // anillo de la moneda
const _white = Color(0xFFFFFFFF);

double _rad(double degrees) => degrees * 3.141592653589793 / 180;

/// Dibuja el glifo en el espacio lógico 1024×1024.
/// [monochrome] pinta silueta blanca y CALA el "$" como negativo (el launcher
/// tiñe el PNG por su alfa, así que el detalle debe vivir en el alfa).
void _drawGlyph(Canvas c, {required bool monochrome}) {
  // Capa propia: el "$" del monochrome se recorta con BlendMode.clear y no
  // debe borrar el fondo de abajo (en el ícono completo el fondo es verde).
  c.saveLayer(null, Paint());

  final potPaint = Paint()..color = _white;
  final coinPaint = Paint()..color = monochrome ? _white : _gold;
  final ringPaint = Paint()
    ..color = _goldDark
    ..style = PaintingStyle.stroke
    ..strokeWidth = 16;
  final sparklePaint = Paint()..color = monochrome ? _white : _gold;

  // 1) La moneda, detrás de la olla (asoma por la boca).
  const coinCenter = Offset(512, 322);
  c.drawCircle(coinCenter, 138, coinPaint);
  if (!monochrome) c.drawCircle(coinCenter, 94, ringPaint);

  // 2) El cuerpo de la olla: un círculo generoso (lectura amable y clara).
  c.drawCircle(const Offset(512, 614), 212, potPaint);

  // 3) La boca (labio) de la olla, sobre la moneda.
  c.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(348, 408, 328, 66),
      const Radius.circular(28),
    ),
    potPaint,
  );

  // 4) El "$" en la panza (verde marca; calado en monochrome): dos arcos
  //    tangentes (la S) + la barra vertical, con puntas redondas.
  final dollarPaint = Paint()
    ..color = _green
    ..style = PaintingStyle.stroke
    ..strokeWidth = 38
    ..strokeCap = StrokeCap.round
    ..blendMode = monochrome ? BlendMode.clear : BlendMode.srcOver;
  // Barra (debajo de la S, mismo color: se funde y se lee como $).
  c.drawLine(const Offset(512, 502), const Offset(512, 762), dollarPaint);
  final sTop = Rect.fromCircle(center: const Offset(512, 574), radius: 58);
  final sBottom = Rect.fromCircle(center: const Offset(512, 690), radius: 58);
  final sPath = Path()
    // Gancho superior: arranca a la derecha (-30°), pasa por arriba y baja
    // por la izquierda hasta la tangencia (90°): barre 240° antihorario.
    ..addArc(sTop, _rad(-30), _rad(-240))
    // Gancho inferior: desde la tangencia (-90°) pasa por la derecha y el
    // fondo hasta 150° (izquierda): barre 240° horario. La S queda abierta
    // arriba-derecha y abajo-izquierda, como debe.
    ..addArc(sBottom, _rad(-90), _rad(240));
  c.drawPath(sPath, dollarPaint);

  // 5) Destello de tesoro (estrella de 4 puntas) arriba a la derecha.
  final sparkle = Path()
    ..moveTo(716, 204)
    ..quadraticBezierTo(724, 240, 760, 248)
    ..quadraticBezierTo(724, 256, 716, 292)
    ..quadraticBezierTo(708, 256, 672, 248)
    ..quadraticBezierTo(708, 240, 716, 204)
    ..close();
  c.drawPath(sparkle, sparklePaint);

  c.restore();
}

Future<Uint8List> _renderPng(
  int size,
  void Function(Canvas canvas) draw,
) =>
    _renderPngSized(size, size, draw);

Future<Uint8List> _renderPngSized(
  int width,
  int height,
  void Function(Canvas canvas) draw,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  draw(canvas);
  final image = await recorder.endRecording().toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

Future<void> _write(String path, Uint8List bytes) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsBytes(bytes);
  // ignore: avoid_print
  print('OK  $path (${bytes.length} bytes)');
}

/// Carga Roboto-Bold desde la caché del SDK de Flutter (en `flutter test` no
/// hay fuentes reales — solo Ahem). `false` si no se encontró: los assets con
/// texto se saltan con aviso en vez de salir con tofu.
Future<bool> _loadBrandFont() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return false;
  final candidates = [
    '$root/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf',
    '$root/bin/cache/artifacts/material_fonts/Roboto-Medium.ttf',
  ];
  for (final path in candidates) {
    final f = File(path);
    if (!f.existsSync()) continue;
    final bytes = await f.readAsBytes();
    final loader = FontLoader('RobotoBrand')
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
    return true;
  }
  return false;
}

void _drawText(Canvas c, String text, Offset at,
    {required double size, required Color color, FontWeight weight = FontWeight.bold}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: 'RobotoBrand',
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: -1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(c, at);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('genera los PNG de marca en assets/icon/', () async {
    // Ícono completo (iOS/base): fondo verde pleno + glifo.
    final full = await _renderPng(1024, (c) {
      c.drawRect(const Rect.fromLTWH(0, 0, 1024, 1024), Paint()..color = _green);
      _drawGlyph(c, monochrome: false);
    });
    await _write('assets/icon/icon_full.png', full);

    // Foreground adaptativo (Android): glifo sobre transparente. El contenido
    // ocupa ~600px centrados → dentro de la zona segura del 66%.
    final foreground = await _renderPng(1024, (c) {
      _drawGlyph(c, monochrome: false);
    });
    await _write('assets/icon/icon_foreground.png', foreground);

    // Monochrome (themed icons Android 13+): pura silueta con alfa.
    final mono = await _renderPng(1024, (c) {
      _drawGlyph(c, monochrome: true);
    });
    await _write('assets/icon/icon_monochrome.png', mono);

    // Vista previa del monochrome sobre fondo oscuro (solo para REVISAR a ojo
    // el calado del $; va a build/, no es un asset).
    final monoPreview = await _renderPng(1024, (c) {
      c.drawRect(
          const Rect.fromLTWH(0, 0, 1024, 1024), Paint()..color = const Color(0xFF333333));
      _drawGlyph(c, monochrome: true);
    });
    await _write('build/icon_monochrome_preview.png', monoPreview);

    // Splash (Android 12+ exige que el contenido quepa en un círculo Ø768 sobre
    // lienzo 1152; escalamos a 0.95 y centramos → todo queda dentro de Ø700).
    final splash = await _renderPng(1152, (c) {
      const f = 0.95;
      c.translate((1152 - 1024 * f) / 2, (1152 - 1024 * f) / 2);
      c.scale(f);
      _drawGlyph(c, monochrome: false);
    });
    await _write('assets/icon/splash_logo.png', splash);

    // --- Assets del LISTING de Play (van a store/, no se empaquetan) ---

    // Ícono de la ficha de Play: 512×512 exactos.
    final play512 = await _renderPngSized(512, 512, (c) {
      c.scale(0.5);
      c.drawRect(const Rect.fromLTWH(0, 0, 1024, 1024), Paint()..color = _green);
      _drawGlyph(c, monochrome: false);
    });
    await _write('store/play/icon_512.png', play512);

    // Feature graphic 1024×500 (con wordmark: exige la fuente del SDK).
    if (await _loadBrandFont()) {
      final feature = await _renderPngSized(1024, 500, (c) {
        c.drawRect(const Rect.fromLTWH(0, 0, 1024, 500), Paint()..color = _green);
        c.save();
        c.translate(40, -20);
        c.scale(0.52);
        _drawGlyph(c, monochrome: false);
        c.restore();
        _drawText(c, 'Guaca', const Offset(470, 140),
            size: 130, color: _white);
        _drawText(c, 'Tus finanzas, tuyas.', const Offset(474, 290),
            size: 44, color: _gold, weight: FontWeight.w500);
      });
      await _write('store/play/feature_graphic.png', feature);
    } else {
      // ignore: avoid_print
      print('AVISO: no se encontró Roboto en el SDK; feature graphic omitido.');
    }
  });
}
