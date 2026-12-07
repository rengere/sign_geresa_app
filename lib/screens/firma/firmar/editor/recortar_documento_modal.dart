import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:firmador_geresa/assets/theme/app_theme.dart';

Future<Uint8List> generarPdfRecortado(Uint8List bytes, Set<int> paginas) async {
	final doc = sf.PdfDocument(inputBytes: bytes);
	try {
		if (paginas.isEmpty || paginas.any((n) => n < 1 || n > doc.pages.count)) {
			throw ArgumentError('Selección de páginas inválida.');
		}
		for (int i = doc.pages.count - 1; i >= 0; i--) {
			if (!paginas.contains(i + 1)) doc.pages.removeAt(i);
		}
		return Uint8List.fromList(await doc.save());
	} finally {
		doc.dispose();
	}
}

class RecortarDocumentoModal extends StatefulWidget {
	final Uint8List bytes;
	final int total;
	final bool recortado;
	final Uint8List? bytesOriginales;
	final int? totalOriginal;
	const RecortarDocumentoModal({super.key, required this.bytes, required this.total, required this.recortado, this.bytesOriginales, this.totalOriginal});

	@override
	State<RecortarDocumentoModal> createState() => _RecortarDocumentoModalState();
}

class _RecortarDocumentoModalState extends State<RecortarDocumentoModal> {
	final _rango = TextEditingController();
	late Set<int> _seleccion = {for (int i = 1; i <= widget.total; i++) i};
	String? _error;
	bool _restaurando = false;
	int get _total => _restaurando ? widget.totalOriginal! : widget.total;
	Uint8List get _bytes => _restaurando ? widget.bytesOriginales! : widget.bytes;
	bool get _todoSeleccionado => _seleccion.length == _total;

	void _restaurar() {
		setState(() {
			_restaurando = true;
			_seleccion = {for (int i = 1; i <= _total; i++) i};
			_rango.clear();
			_error = null;
		});
	}

	@override
	void dispose() {
		_rango.dispose();
		super.dispose();
	}

	void _seleccionarRango() {
		final resultado = <int>{};
		for (final parte in _rango.text.split(',')) {
			final match = RegExp(r'^\s*(\d+)\s*(?:-\s*(\d+)\s*)?$').firstMatch(parte);
			final inicio = int.tryParse(match?.group(1) ?? '');
			final fin = int.tryParse(match?.group(2) ?? '') ?? inicio;
			if (inicio == null || fin == null || inicio < 1 || fin < inicio || fin > _total) {
				setState(() => _error = 'Introduce páginas o rangos entre 1 y ${_total}.');
				return;
			}
			for (int n = inicio; n <= fin; n++) { resultado.add(n); }
		}
		setState(() { _seleccion = resultado; _error = null; });
	}

	void _alternar(int n) => setState(() { if (!_seleccion.remove(n)) _seleccion.add(n); });

	@override
	Widget build(BuildContext context) {
		final purple = context.primaryPurple;
		return Dialog(
			child: SizedBox(
				width: 820,
				height: MediaQuery.sizeOf(context).height * .84,
				child: Padding(
					padding: const EdgeInsets.all(24),
					child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
						Row(children: [Icon(Icons.content_cut_rounded, color: purple), const SizedBox(width: 12), const Expanded(child: Text('Recortar documento', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))), IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close))]),
						const Text('Selecciona las páginas que deseas conservar.'),
						const Divider(height: 24),
						Row(children: [
							const Expanded(child: Text('Seleccionar páginas específicas', style: TextStyle(fontWeight: FontWeight.w600))),
							Text(_todoSeleccionado ? 'Deseleccionar todo' : 'Seleccionar todo'),
							const SizedBox(width: 8),
							Switch(value: _todoSeleccionado, activeColor: purple, onChanged: (valor) => setState(() {
								_seleccion = valor ? {for (int i = 1; i <= _total; i++) i} : <int>{};
							})),
						]),
						const SizedBox(height: 8),
						Row(children: [
							Expanded(child: TextField(controller: _rango, onSubmitted: (_) => _seleccionarRango(), onChanged: (_) { if (_error != null) setState(() => _error = null); }, decoration: InputDecoration(hintText: '1, 3, 5-8', errorText: _error, border: const OutlineInputBorder()))),
							const SizedBox(width: 8),
							Tooltip(message: 'Seleccionar páginas', child: FilledButton(style: FilledButton.styleFrom(backgroundColor: purple, minimumSize: const Size(48, 48), padding: EdgeInsets.zero), onPressed: _seleccionarRango, child: const Icon(Icons.check))),
						]),
						const SizedBox(height: 6),
						const Text('Usa comas para páginas individuales y guiones para rangos. Ej.: 1, 3, 5-8.', style: TextStyle(fontSize: 12)),
						const Divider(height: 24),
						Expanded(child: GridView.builder(
							gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 230, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: .69),
							itemCount: _total,
							itemBuilder: (context, i) {
								final n = i + 1;
								final activa = _seleccion.contains(n);
								return InkWell(onTap: () => _alternar(n), child: Column(children: [
									Expanded(child: Container(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6), border: Border.all(color: activa ? purple : Colors.grey.shade400, width: 2)), child: Stack(fit: StackFit.expand, children: [
										Padding(padding: const EdgeInsets.all(8), child: _Miniatura(key: ValueKey('${_restaurando}_$n'), bytes: _bytes, pagina: n)),
										Positioned(top: 2, right: 2, child: Material(color: Colors.white, borderRadius: BorderRadius.circular(4), child: Checkbox(value: activa, activeColor: purple, onChanged: (_) => _alternar(n)))),
									]))),
									const SizedBox(height: 4), Text('Página $n', style: TextStyle(color: activa ? purple : context.textGrey)),
								]));
							},
						)),
						const Divider(height: 24),
						Text('Total: $_total páginas · ${_seleccion.length} seleccionadas', style: TextStyle(color: purple, fontWeight: FontWeight.w600)),
						const SizedBox(height: 6),
						const Text('Al cambiar las páginas se reinician las posiciones de sellos, QR y correlativo. Las notas del original se conservan por separado.', style: TextStyle(fontSize: 12)),
						const SizedBox(height: 12),
						Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
							if (widget.recortado && widget.bytesOriginales != null && widget.totalOriginal != null) TextButton(onPressed: _restaurar, child: const Text('Restaurar documento original')),
							TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
							FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: purple), onPressed: _seleccion.isEmpty || (!_restaurando && _todoSeleccionado) ? null : () => Navigator.pop(context, (desdeOriginal: _restaurando, paginas: Set<int>.of(_seleccion))), icon: const Icon(Icons.check), label: const Text('Confirmar')),
						]),
					]),
				),
			),
		);
	}
}

class _Miniatura extends StatefulWidget {
	final Uint8List bytes;
	final int pagina;
	const _Miniatura({super.key, required this.bytes, required this.pagina});
	@override
	State<_Miniatura> createState() => _MiniaturaState();
}

class _MiniaturaState extends State<_Miniatura> {
	ui.Image? _imagen;
	bool _error = false;
	@override
	void initState() { super.initState(); _cargar(); }
	Future<void> _cargar() async {
		try {
			final doc = await PdfDocument.openData(widget.bytes);
			try {
				if (!mounted) return;
				final pagina = doc.pages[widget.pagina - 1];
				final imagen = await pagina.render(fullWidth: 240, fullHeight: 240 * pagina.height / pagina.width);
				if (imagen == null) throw StateError('Miniatura no disponible');
				try {
					final resultado = await imagen.createImage();
					if (!mounted) { resultado.dispose(); return; }
					setState(() => _imagen = resultado);
				} finally { imagen.dispose(); }
			} finally { await doc.dispose(); }
		} catch (_) { if (mounted) setState(() => _error = true); }
	}
	@override
	void dispose() { _imagen?.dispose(); super.dispose(); }
	@override
	Widget build(BuildContext context) => _imagen != null ? RawImage(image: _imagen, fit: BoxFit.contain) : Center(child: _error ? const Icon(Icons.broken_image_outlined, color: Colors.grey) : const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)));
}
