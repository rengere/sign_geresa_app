import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';

class BotonAbrirExterno extends StatelessWidget {
	final bool esWord, habilitado;
	final String? ruta;
	final VoidCallback editarWord;
	const BotonAbrirExterno({super.key, required this.esWord, required this.ruta, required this.habilitado, required this.editarWord});
	@override
	Widget build(BuildContext context) => Material(color: context.primaryPurple, borderRadius: BorderRadius.circular(context.radiusMd), child: IconButton(tooltip: esWord ? 'Editar' : 'Abrir externo con PDF', icon: Icon(esWord ? Icons.edit_note_rounded : Icons.open_in_new_rounded), color: Colors.white, onPressed: !habilitado || ruta == null ? null : esWord ? editarWord : () async {
		try {
			if (!await File(ruta!).exists()) throw StateError('No se encontró el documento original.');
			final resultado = await Process.run('explorer.exe', [ruta!]);
			if (resultado.exitCode != 0 && resultado.exitCode != 1) throw StateError('No se pudo abrir el PDF.');
		} catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
	}));
}
