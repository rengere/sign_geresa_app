import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:firmador_geresa/assets/theme/app_theme.dart';

class FormatoTextoDocumento {
	final String familia;
	final double fuente, opacidad;
	final bool negrita, cursiva;
	final TextAlign alineacion;
	const FormatoTextoDocumento({this.familia = 'Arial Narrow', this.fuente = 11, this.opacidad = 1, this.negrita = false, this.cursiva = false, this.alineacion = TextAlign.left});
	FormatoTextoDocumento cambiar({String? familia, double? fuente, double? opacidad, bool? negrita, bool? cursiva, TextAlign? alineacion}) => FormatoTextoDocumento(familia: familia ?? this.familia, fuente: fuente ?? this.fuente, opacidad: opacidad ?? this.opacidad, negrita: negrita ?? this.negrita, cursiva: cursiva ?? this.cursiva, alineacion: alineacion ?? this.alineacion);
}

/// Un texto ya colocado sobre el documento (puede haber varios a la vez).
/// Cada uno conserva su propio texto, formato, página, posición y tamaño,
/// de forma independiente de los demás.
class TextoColocado {
	final String id;
	final String texto;
	final FormatoTextoDocumento formato;
	final int pagina;
	final Offset posicion; // Porcentual (0..1) relativa a la página.
	final Size medida;

	const TextoColocado({
		required this.id,
		required this.texto,
		required this.formato,
		required this.pagina,
		required this.posicion,
		required this.medida,
	});

	TextoColocado copyWith({String? texto, int? pagina, Offset? posicion, Size? medida}) => TextoColocado(
		id: id,
		texto: texto ?? this.texto,
		formato: formato,
		pagina: pagina ?? this.pagina,
		posicion: posicion ?? this.posicion,
		medida: medida ?? this.medida,
	);
}

class TextoDocumentoVisual extends StatelessWidget {
	final String texto;
	final FormatoTextoDocumento formato;
	final double ancho, alto;
	final bool mostrarTexto;
	final bool resaltado; // Borde sólido mientras se edita.
	const TextoDocumentoVisual({super.key, required this.texto, required this.formato, required this.ancho, required this.alto, this.mostrarTexto = true, this.resaltado = false});

	/// Separación horizontal entre el borde del cuadro y el texto.
	static const double margen = 2;

	/// Estilo único para el texto pintado, el impreso en el PDF y el editable.
	/// Con `inherit: false` el tema de la app no puede cambiarle el interletrado
	/// ni nada más, así que las líneas cortan igual en los tres casos.
	static TextStyle estilo(FormatoTextoDocumento formato) => TextStyle(
		inherit: false,
		fontFamily: formato.familia,
		fontFamilyFallback: const ['Arial', 'Segoe UI'],
		fontSize: formato.fuente,
		fontWeight: formato.negrita ? FontWeight.bold : FontWeight.normal,
		fontStyle: formato.cursiva ? FontStyle.italic : FontStyle.normal,
		color: Colors.black.withValues(alpha: formato.opacidad),
		height: 1,
		letterSpacing: 0,
		wordSpacing: 0,
		textBaseline: TextBaseline.alphabetic,
		decoration: TextDecoration.none,
	);

	static TextPainter _painter(String texto, FormatoTextoDocumento formato, double ancho) => TextPainter(
		text: TextSpan(text: texto, style: estilo(formato)),
		textDirection: TextDirection.ltr, textAlign: formato.alineacion, textScaler: TextScaler.noScaling,
	)..layout(maxWidth: math.max(1.0, ancho - margen * 2));

	/// Posición del texto pintado dentro del cuadro.
	static Offset _origen(Size size, TextPainter p, TextAlign alineacion) => Offset(
		alineacion == TextAlign.left ? margen : alineacion == TextAlign.right ? size.width - p.width - margen : (size.width - p.width) / 2,
		(size.height - p.height) / 2,
	);

	static Size medir(String texto, FormatoTextoDocumento formato, double maxAncho) {
		final p = _painter(texto, formato, maxAncho);
		// Se redondea hacia arriba: un ancho "justo" con decimales puede cortar la línea.
		final size = Size(math.min(maxAncho, math.max(50.0, p.width.ceilToDouble() + margen * 2)), math.max(70.0, p.height.ceilToDouble() + margen * 2));
		p.dispose();
		return size;
	}

	static void pintar(Canvas canvas, Size size, String texto, FormatoTextoDocumento formato) {
		final p = _painter(texto, formato, size.width);
		p.paint(canvas, _origen(size, p, formato.alineacion));
		p.dispose();
	}

	/// Rectángulo (dentro de [size]) donde caen las letras dibujadas.
	static Rect glyphRect(Size size, String texto, FormatoTextoDocumento formato) {
		final p = _painter(texto, formato, size.width);
		final rect = _origen(size, p, formato.alineacion) & p.size;
		p.dispose();
		return rect;
	}

	/// Índice del carácter más cercano a [punto] (coordenadas del cuadro).
	static int posicionEnTexto(Size size, String texto, FormatoTextoDocumento formato, Offset punto) {
		final p = _painter(texto, formato, size.width);
		final posicion = p.getPositionForOffset(punto - _origen(size, p, formato.alineacion)).offset;
		p.dispose();
		return posicion.clamp(0, texto.length);
	}

	static Future<void> dibujar(sf.PdfPage page, Offset pos, String texto, FormatoTextoDocumento formato, Size size) async {
		final x = pos.dx * page.size.width;
		final y = pos.dy * page.size.height;
		if (x < 0 || y < 0 || x + size.width > page.size.width + 0.01 || y + size.height > page.size.height + 0.01) {
			throw StateError('El texto no cabe en la página. Reduce su tamaño o recolócalo.');
		}
		final recorder = ui.PictureRecorder();
		final canvas = Canvas(recorder)..scale(4);
		pintar(canvas, size, texto, formato);
		final picture = recorder.endRecording();
		try {
			final image = await picture.toImage((size.width * 4).ceil(), (size.height * 4).ceil());
			try {
				final data = await image.toByteData(format: ui.ImageByteFormat.png);
				if (data == null) throw StateError('No se pudo generar el texto.');
				page.graphics.drawImage(sf.PdfBitmap(data.buffer.asUint8List()), Rect.fromLTWH(x, y, size.width, size.height));
			} finally { image.dispose(); }
		} finally { picture.dispose(); }
	}

	/// Imprime todos los [textos] abriendo y guardando el PDF una sola vez.
	static Future<Uint8List> incorporar(Uint8List bytes, List<TextoColocado> textos) async {
		final doc = sf.PdfDocument(inputBytes: bytes);
		try {
			for (final t in textos) {
				await dibujar(doc.pages[t.pagina - 1], t.posicion, t.texto, t.formato, t.medida);
			}
			return Uint8List.fromList(await doc.save());
		} finally { doc.dispose(); }
	}

	@override
	Widget build(BuildContext context) => SizedBox(
		width: ancho, height: alto,
		child: Stack(fit: StackFit.expand, children: [
			DecoratedBox(decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.3), border: Border.all(color: context.primaryPurple.withValues(alpha: resaltado ? 1 : 0.3), width: 1.5), borderRadius: BorderRadius.circular(4))),
			if (mostrarTexto) CustomPaint(painter: _PintorTexto(texto, formato)),
			Positioned(top: 2, right: 2, child: Icon(Icons.drag_indicator, size: 14, color: context.textGrey.withValues(alpha: 0.5))),
		]),
	);
}

class _PintorTexto extends CustomPainter {
	final String texto;
	final FormatoTextoDocumento formato;
	const _PintorTexto(this.texto, this.formato);
	@override
	void paint(Canvas canvas, Size size) => TextoDocumentoVisual.pintar(canvas, size, texto, formato);
	@override
	bool shouldRepaint(covariant _PintorTexto oldDelegate) => oldDelegate.texto != texto || oldDelegate.formato != formato;
}
