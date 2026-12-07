import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';

class BotonAbrirExterno extends StatelessWidget {
	final bool esWord, habilitado;
	final String? ruta;
	final Uint8List? pdfTemporal;
	final VoidCallback editarWord;
	const BotonAbrirExterno({super.key, required this.esWord, required this.ruta, required this.habilitado, required this.editarWord, this.pdfTemporal});
	@override
	Widget build(BuildContext context) => Material(color: context.primaryPurple, borderRadius: BorderRadius.circular(context.radiusMd), child: IconButton(tooltip: esWord ? 'Editar' : 'Abrir externo con PDF', icon: Icon(esWord ? Icons.edit_note_rounded : Icons.open_in_new_rounded), color: Colors.white, onPressed: !habilitado || (ruta == null && pdfTemporal == null) ? null : esWord ? editarWord : () async {
		try {
			String? destino = ruta;
			if (pdfTemporal != null) {
				final dir = await Directory.systemTemp.createTemp('geresa_recorte_');
				final archivo = File('${dir.path}${Platform.pathSeparator}documento.pdf');
				await archivo.writeAsBytes(pdfTemporal!, flush: true);
				destino = archivo.path;
			}
			if (destino == null || !await File(destino).exists()) throw StateError('No se encontró el documento original.');
			final resultado = await Process.run('explorer.exe', [destino]);
			if (resultado.exitCode != 0 && resultado.exitCode != 1) throw StateError('No se pudo abrir el PDF.');
		} catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
	}));
}
