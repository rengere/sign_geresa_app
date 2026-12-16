import 'dart:async';
import 'dart:io';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';


class FileDropZone extends StatefulWidget {
	final double width;
	final double height;
	final String titulo;
	final String subtitulo;
	final double? tamanoMaximoMB;
	final List<String> formatosPermitidos;
	final FutureOr<void> Function(String path, String nombre) onFileDropped;
	final String mensajeProcesando;
	final bool mostrarFormatos;
	final bool verificandoConfiguracion;
	final bool arrastrePaginaCompleta;

	const FileDropZone({
		super.key,
		required this.width,
		required this.height,
		required this.titulo,
		required this.subtitulo,
		this.tamanoMaximoMB,
		required this.formatosPermitidos,
		required this.onFileDropped,
		this.mensajeProcesando = 'Procesando documento...',
		this.mostrarFormatos = false,
		this.verificandoConfiguracion = false,
		this.arrastrePaginaCompleta = false,
	}) : assert(tamanoMaximoMB == null || tamanoMaximoMB > 0),
		assert(formatosPermitidos.length > 0);

	@override
	State<FileDropZone> createState() => _FileDropZoneState();
}

class _FileDropZoneState extends State<FileDropZone> {
	bool _isDragging = false;
	bool _ocupado = false;
	bool _seleccionando = false;
	int? get _tamanoMaximo {
		final limite = widget.tamanoMaximoMB;
		return limite == null ? null : (limite * 1024 * 1024).floor();
	}

	List<String> get _extensionesPermitidas => widget.formatosPermitidos
		.map((ext) => ext.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), ''))
		.where((ext) => ext.isNotEmpty)
		.toSet()
		.toList();

	String get _limiteTexto => widget.tamanoMaximoMB.toString().replaceFirst(RegExp(r'\.0$'), '');

	bool _extensionPermitida(String path) {
		final pathMin = path.toLowerCase();
		return _extensionesPermitidas.any((ext) => pathMin.endsWith('.$ext'));
	}

	Future<void> _procesarArchivo(String path) async {
		if (!_extensionPermitida(path)) {
			if (mounted) {
				ScaffoldMessenger.of(context).showSnackBar(
					SnackBar(content: Text('Formatos permitidos: ${_extensionesPermitidas.join(", ")}.')),
				);
			}
			return;
		}

		final archivo = File(path);
		final nombre = path.split(Platform.pathSeparator).last;

		final limite = _tamanoMaximo;
		if (limite != null) {
			try {
				final tamano = await archivo.length();
				if (!mounted) return;

				if (tamano > limite) {
					final tamanoMb = (tamano / (1024 * 1024)).toStringAsFixed(2);
					ScaffoldMessenger.of(context).showSnackBar(
						SnackBar(content: Text('El documento pesa $tamanoMb MB. El tamaño máximo permitido es de $_limiteTexto MB.')),
					);
					return;
				}
			} catch (e) {
				if (mounted) {
					ScaffoldMessenger.of(context).showSnackBar(
						const SnackBar(content: Text('No se pudo comprobar el tamaño del documento.')),
					);
				}
				return;
			}
		}

		if (!mounted) return;
		await widget.onFileDropped(archivo.path, nombre);
	}

	Future<void> _ejecutar({String? ruta}) async {
		if (_ocupado || widget.verificandoConfiguracion || !mounted) return;
		setState(() {
			_ocupado = true;
			_seleccionando = ruta == null;
			_isDragging = false;
		});
		try {
			if (ruta == null) {
				final resultado = await FilePicker.platform.pickFiles(
					type: FileType.custom,
					allowedExtensions: _extensionesPermitidas,
					withData: false,
				);
				ruta = resultado?.files.single.path;
			}
			if (!mounted || ruta == null) return;
			setState(() => _seleccionando = false);
			await _procesarArchivo(ruta);
		} catch (e) {
			if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error al abrir documento: $e')));
		} finally {
			if (mounted) setState(() { _ocupado = false; _seleccionando = false; });
		}
	}

		@override
	Widget build(BuildContext context) {
		final arrastrando = _isDragging && !_ocupado && !widget.verificandoConfiguracion;
		final resaltarBoton = arrastrando && !widget.arrastrePaginaCompleta;

		final boton = Container(
			width: widget.width,
			height: widget.height,
			decoration: BoxDecoration(
				color: resaltarBoton ? context.primaryPurple.withValues(alpha: 0.05) : context.surfaceWhite,
				borderRadius: BorderRadius.circular(context.radiusXl),
				border: Border.all(
					color: resaltarBoton ? context.primaryPurple : context.borderColor,
					width: 2,
				),
				boxShadow: resaltarBoton ? AppTheme.shadowMd : AppTheme.shadowSm,
			),
			child: Material(
				color: Colors.transparent,
				child: InkWell(
					onTap: _ocupado || widget.verificandoConfiguracion ? null : () => _ejecutar(),
					borderRadius: BorderRadius.circular(context.radiusXl),
					child: Column(
						mainAxisAlignment: MainAxisAlignment.center,
						children: [
							if (widget.verificandoConfiguracion && !_ocupado) ...[
								CircularProgressIndicator(color: context.primaryPurple),
								const SizedBox(height: AppTheme.spaceLg),
								const Text(
									'Comprobando configuración...',
									style: TextStyle(
										fontSize: 18,
										fontWeight: FontWeight.w600,
									),
								),
							] else if (_ocupado) ...[
								CircularProgressIndicator(color: context.primaryPurple),
								const SizedBox(height: AppTheme.spaceLg),
								Text(
									_seleccionando ? 'Seleccionando documento...' : widget.mensajeProcesando,
									style: TextStyle(
										fontSize: 18,
										fontWeight: FontWeight.w600,
										color: context.textDark,
									),
								),
							] else ...[
								Icon(
									resaltarBoton ? Icons.file_download_outlined : Icons.cloud_upload_outlined,
									size: 64,
									color: resaltarBoton ? context.primaryPurple : context.textGrey,
								),
								const SizedBox(height: AppTheme.spaceLg),
								Text(
									widget.titulo,
									style: TextStyle(
										fontSize: 18,
										fontWeight: FontWeight.w600,
										color: resaltarBoton ? context.primaryPurple : context.textDark,
									),
								),
								const SizedBox(height: AppTheme.spaceSm),
								Text(
									widget.subtitulo,
									style: TextStyle(
										fontSize: 14,
										color: context.textGrey,
									),
								),
								if (widget.mostrarFormatos) ...[
									const SizedBox(height: 12),
									Wrap(
										spacing: 10,
										alignment: WrapAlignment.center,
										children: [
											for (final formato in _extensionesPermitidas)
												Container(
													padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
													decoration: BoxDecoration(
														color: widget.arrastrePaginaCompleta
															? Colors.transparent
															: (formato == 'pdf'
																? const Color(0xFFFEE2E2)
																: const Color(0xFFDBEAFE)),
														borderRadius: BorderRadius.circular(8),
													),
													child: Text(
														formato.toUpperCase(),
														style: TextStyle(
															fontSize: 16,
															fontWeight: FontWeight.bold,
															color: formato == 'pdf'
																? const Color(0xFFB91C1C)
																: const Color(0xFF1D4ED8),
														),
													),
												),
										],
									),
								],
								if (widget.tamanoMaximoMB != null) ...[
									const SizedBox(height: AppTheme.spaceSm),
									Text(
										'Tamaño máximo: $_limiteTexto MB',
										style: TextStyle(
											fontSize: 12,
											color: context.textGrey,
										),
									),
								],
							],
						],
					),
				),
			),
		);

		return DropTarget(
			onDragEntered: (_) {
				if (!_ocupado && !widget.verificandoConfiguracion) {
					setState(() => _isDragging = true);
				}
			},
			onDragExited: (_) => setState(() => _isDragging = false),
			onDragDone: (details) {
				setState(() => _isDragging = false);
				if (details.files.isNotEmpty) {
					_ejecutar(ruta: details.files.first.path);
				}
			},
			child: widget.arrastrePaginaCompleta
				? SizedBox.expand(
					child: Stack(
						fit: StackFit.expand,
						children: [
							// RESALTADO VISUAL DEL ÁREA DE ARRASTRE
							Positioned(
								top: 0,
								left: 0,
								right: 12,
								bottom: 12,
								child: IgnorePointer(
									child: DecoratedBox(
										decoration: BoxDecoration(
											color: arrastrando
												? context.primaryPurple.withValues(alpha: 0.05)
												: Colors.transparent,
											border: Border.all(
												color: arrastrando
													? context.primaryPurple
													: Colors.transparent,
												width: 2,
											),
										),
									),
								),
							),

							// BOTÓN DE SELECCIÓN DE DOCUMENTOS
							Align(
								alignment: const Alignment(0, -0.4),
								child: boton,
							),
						],
					),
				)
				: boton,
		);
	}





}