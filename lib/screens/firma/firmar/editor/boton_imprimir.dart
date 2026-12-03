import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'dart:io';
import 'package:firmador_geresa/assets/theme/app_theme.dart';

class BotonImprimir extends StatelessWidget {
	final Uint8List bytes;
	final bool habilitado;
	const BotonImprimir({super.key, required this.bytes, required this.habilitado});
	@override
	Widget build(BuildContext context) => Material(color: context.surfaceWhite, elevation: 2, borderRadius: BorderRadius.circular(context.radiusMd), child: IconButton(tooltip: 'Imprimir documento', icon: const Icon(Icons.print_outlined, size: 20), color: context.textDark, onPressed: !habilitado || bytes.isEmpty ? null : () async {
		try { final dir = await Directory.systemTemp.createTemp('geresa_print_');
			final archivo = File('${dir.path}${Platform.pathSeparator}documento.pdf');
			await archivo.writeAsBytes(bytes, flush: true);
			final resultado = await Process.run('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', r"$ErrorActionPreference='Stop'; Start-Process -FilePath $env:GERESA_PRINT_PDF -Verb Print"], environment: {'GERESA_PRINT_PDF': archivo.path});
			if (resultado.exitCode != 0) throw StateError('El lector PDF predeterminado no admite impresión externa. Abre el documento externamente e imprime desde allí.'); }
		catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error al imprimir: $e'))); }
	}));
}
