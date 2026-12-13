import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';
import 'package:firmador_geresa/services/log_service.dart';

class Diagnostico extends StatefulWidget {
	const Diagnostico({super.key});

	@override
	State<Diagnostico> createState() => _DiagnosticoState();
}

class _DiagnosticoState extends State<Diagnostico> {
	bool _ocupado = false;

	void _mensaje(String mensaje) {
		if (!mounted) return;
		ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensaje)));
	}

	Future<void> _exportar() async {
		if (_ocupado) return;
		setState(() => _ocupado = true);
		try {
			if (LogService.contenidoParaExportar().trim().isEmpty) {
				_mensaje('No hay registros de errores para exportar.');
				return;
			}
			final fecha = DateTime.now().toIso8601String().split('.').first.replaceAll(':', '-').replaceAll('T', '_');
			final perfil = Platform.environment['USERPROFILE'];
			final documentos = perfil == null ? null : Directory('$perfil\\Documents');
			final destino = await getSaveLocation(
				suggestedName: 'FirmaGERESA_errores_$fecha.txt',
				initialDirectory: documentos != null && await documentos.exists() ? documentos.path : null,
				acceptedTypeGroups: const [XTypeGroup(label: 'Archivo de texto', extensions: ['txt'])],
			);
			if (destino == null || !mounted) return;
			final contenido = LogService.contenidoParaExportar();
			if (contenido.trim().isEmpty) {
				_mensaje('No hay registros de errores para exportar.');
				return;
			}
			// Exportar una copia; nunca entregar la ruta de los originales.
			if (!destino.path.toLowerCase().endsWith('.txt')) {
				_mensaje('Selecciona un nombre con extensión .txt.');
				return;
			}
			final ruta = destino.path;
			await File(ruta).writeAsString(contenido, flush: true);
			_mensaje('Registros exportados correctamente.');
		} catch (_) {
			_mensaje('No se pudieron exportar los registros.');
		} finally {
			if (mounted) setState(() => _ocupado = false);
		}
	}

	Future<void> _limpiar() async {
		if (_ocupado) return;
		setState(() => _ocupado = true);
		try {
			final confirmar = await showDialog<bool>(
				context: context,
				builder: (context) => AlertDialog(
					title: const Text('Limpiar registros'),
					content: const Text('Se eliminará el historial de errores. Esta acción no se puede deshacer.'),
					actions: [
						TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
						TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Limpiar')),
					],
				),
			);
			if (confirmar != true || !mounted) return;
			LogService.limpiar();
			_mensaje('Registros eliminados correctamente.');
		} catch (_) {
			_mensaje('No se pudieron limpiar todos los registros.');
		} finally {
			if (mounted) setState(() => _ocupado = false);
		}
	}

	@override
	Widget build(BuildContext context) {
		return Scaffold(
			backgroundColor: Colors.transparent,
			body: Padding(
				padding: const EdgeInsets.only(top: 0, right: 0, bottom: 0, left: 0),
				child: SingleChildScrollView(
					child: Column(
						crossAxisAlignment: CrossAxisAlignment.start,
						children: [
							Text('Diagnóstico', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: context.textDark)),
							const SizedBox(height: 8),
							Text('Gestiona los registros de errores de Firma GERESA.', style: TextStyle(fontSize: 14, color: context.textGrey)),
							const SizedBox(height: 24),
							_fila(context, Icons.description_outlined, 'Exportar registros', 'Guarda una copia para soporte técnico.', ElevatedButton.icon(onPressed: _ocupado ? null : _exportar, icon: const Icon(Icons.download), label: const Text('Exportar'))),
							Divider(color: context.borderColor, height: 1),
							_fila(context, Icons.delete_outline, 'Limpiar registros', 'Elimina el historial de errores almacenado.', OutlinedButton.icon(onPressed: _ocupado ? null : _limpiar, icon: const Icon(Icons.delete_outline), label: const Text('Limpiar'))),
						],
					),
				),
			),
		);
	}

	Widget _fila(BuildContext context, IconData icono, String titulo, String descripcion, Widget accion) {
		return Padding(
			padding: const EdgeInsets.symmetric(vertical: 12),
			child: Row(
				children: [
					Icon(icono, color: context.primaryPurple),
					const SizedBox(width: 12),
					Expanded(child: Column(
						crossAxisAlignment: CrossAxisAlignment.start,
						children: [
							Text(titulo, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: context.textDark)),
							const SizedBox(height: 4),
							Text(descripcion, style: TextStyle(fontSize: 14, color: context.textGrey)),
						],
					)),
					const SizedBox(width: 16),
					accion,
				],
			),
		);
	}
}
