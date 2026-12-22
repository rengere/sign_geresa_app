import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:firmador_geresa/assets/theme/app_theme.dart';

class TextoDocumentoVisual extends StatelessWidget {
	final String texto;
	final double fuente, ancho, alto;
	const TextoDocumentoVisual({super.key, required this.texto, required this.fuente, required this.ancho, required this.alto});

	static TextPainter _painter(String texto, double fuente, double ancho) => TextPainter(
		text: TextSpan(text: texto, style: TextStyle(fontSize: fuente, fontWeight: FontWeight.bold, color: Colors.black, height: 1)),
		textDirection: TextDirection.ltr, textAlign: TextAlign.center, textScaler: TextScaler.noScaling,
	)..layout(maxWidth: math.max(1.0, ancho - 4));

	static Size medir(String texto, double fuente, double maxAncho) {
		final p = _painter(texto, fuente, maxAncho);
		final size = Size(math.min(maxAncho, math.max(50.0, p.width + 4)), math.max(70.0, p.height + 4));
		p.dispose();
		return size;
	}

	static void pintar(Canvas canvas, Size size, String texto, double fuente) {
		final p = _painter(texto, fuente, size.width);
		p.paint(canvas, Offset((size.width - p.width) / 2, (size.height - p.height) / 2));
		p.dispose();
	}

	static Future<void> dibujar(sf.PdfPage page, Offset pos, String texto, double fuente, Size size) async {
		final x = pos.dx * page.size.width;
		final y = pos.dy * page.size.height;
		if (x < 0 || y < 0 || x + size.width > page.size.width + 0.01 || y + size.height > page.size.height + 0.01) {
			throw StateError('El texto no cabe en la página. Reduce su tamaño o recolócalo.');
		}
		final recorder = ui.PictureRecorder();
		final canvas = Canvas(recorder)..scale(4);
		pintar(canvas, size, texto, fuente);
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

	static Future<Uint8List> incorporar(Uint8List bytes, int pagina, Offset pos, String texto, double fuente, Size size) async {
		final doc = sf.PdfDocument(inputBytes: bytes);
		try {
			await dibujar(doc.pages[pagina - 1], pos, texto, fuente, size);
			return Uint8List.fromList(await doc.save());
		} finally { doc.dispose(); }
	}

	@override
	Widget build(BuildContext context) => SizedBox(
		width: ancho, height: alto,
		child: Stack(fit: StackFit.expand, children: [
			DecoratedBox(decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.3), border: Border.all(color: context.primaryPurple.withValues(alpha: 0.3), width: 1.5), borderRadius: BorderRadius.circular(4))),
			CustomPaint(painter: _PintorTexto(texto, fuente)),
			Positioned(top: 2, right: 2, child: Icon(Icons.drag_indicator, size: 14, color: context.textGrey.withValues(alpha: 0.5))),
		]),
	);
}

class _PintorTexto extends CustomPainter {
	final String texto;
	final double fuente;
	const _PintorTexto(this.texto, this.fuente);
	@override
	void paint(Canvas canvas, Size size) => TextoDocumentoVisual.pintar(canvas, size, texto, fuente);
	@override
	bool shouldRepaint(covariant _PintorTexto oldDelegate) => oldDelegate.texto != texto || oldDelegate.fuente != fuente;
}
