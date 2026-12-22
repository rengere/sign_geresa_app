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

class TextoDocumentoVisual extends StatelessWidget {
	final String texto;
	final FormatoTextoDocumento formato;
	final double ancho, alto;
	const TextoDocumentoVisual({super.key, required this.texto, required this.formato, required this.ancho, required this.alto});

	static TextPainter _painter(String texto, FormatoTextoDocumento formato, double ancho) => TextPainter(
		text: TextSpan(text: texto, style: TextStyle(fontFamily: formato.familia, fontFamilyFallback: const ['Arial', 'Segoe UI'], fontSize: formato.fuente, fontWeight: formato.negrita ? FontWeight.bold : FontWeight.normal, fontStyle: formato.cursiva ? FontStyle.italic : FontStyle.normal, color: Colors.black.withValues(alpha: formato.opacidad), height: 1)),
		textDirection: TextDirection.ltr, textAlign: formato.alineacion, textScaler: TextScaler.noScaling,
	)..layout(maxWidth: math.max(1.0, ancho - 4));

	static Size medir(String texto, FormatoTextoDocumento formato, double maxAncho) {
		final p = _painter(texto, formato, maxAncho);
		final size = Size(math.min(maxAncho, math.max(50.0, p.width + 4)), math.max(70.0, p.height + 4));
		p.dispose();
		return size;
	}

	static void pintar(Canvas canvas, Size size, String texto, FormatoTextoDocumento formato) {
		final p = _painter(texto, formato, size.width);
		p.paint(canvas, Offset(formato.alineacion == TextAlign.left ? 2 : formato.alineacion == TextAlign.right ? size.width - p.width - 2 : (size.width - p.width) / 2, (size.height - p.height) / 2));
		p.dispose();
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

	static Future<Uint8List> incorporar(Uint8List bytes, int pagina, Offset pos, String texto, FormatoTextoDocumento formato, Size size) async {
		final doc = sf.PdfDocument(inputBytes: bytes);
		try {
			await dibujar(doc.pages[pagina - 1], pos, texto, formato, size);
			return Uint8List.fromList(await doc.save());
		} finally { doc.dispose(); }
	}

	@override
	Widget build(BuildContext context) => SizedBox(
		width: ancho, height: alto,
		child: Stack(fit: StackFit.expand, children: [
			DecoratedBox(decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.3), border: Border.all(color: context.primaryPurple.withValues(alpha: 0.3), width: 1.5), borderRadius: BorderRadius.circular(4))),
			CustomPaint(painter: _PintorTexto(texto, formato)),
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
