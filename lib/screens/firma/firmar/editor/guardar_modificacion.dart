import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

Future<bool> guardarModificacion(BuildContext context, Uint8List bytes, String nombre) async {
	final ruta = await FilePicker.platform.saveFile(dialogTitle: 'Guardar documento modificado', fileName: '${p.basenameWithoutExtension(nombre)}_modificado.pdf', type: FileType.custom, allowedExtensions: ['pdf']);
	if (ruta == null || !context.mounted) return false;
	final destino = ruta.toLowerCase().endsWith('.pdf') ? ruta : '$ruta.pdf';
	final archivo = File(destino);
	if (await archivo.exists()) {
		if (!context.mounted) return false;
		final confirmar = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Reemplazar archivo'), content: const Text('El archivo ya existe. ¿Deseas reemplazarlo?'), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')), TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reemplazar'))]));
		if (confirmar != true) return false;
	}
	await archivo.writeAsBytes(bytes, flush: true);
	try {
		final resultado = await Process.run('powershell.exe', [
			'-NoProfile',
			'-NonInteractive',
			'-Command',
			r"$ErrorActionPreference = 'Stop'; Start-Process -FilePath $env:GERESA_DOCUMENTO_GUARDADO",
		], environment: {'GERESA_DOCUMENTO_GUARDADO': archivo.absolute.path});
		if (resultado.exitCode != 0) {
			throw StateError('No se pudo abrir el documento guardado.');
		}
		if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Documento modificado guardado correctamente.')));
	} catch (_) {
		if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('El documento se guardó correctamente, pero no se pudo abrir automáticamente.')));
	}
	return true;
}
