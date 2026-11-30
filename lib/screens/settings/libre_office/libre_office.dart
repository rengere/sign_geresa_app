import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';
import 'package:firmador_geresa/assets/tools/files_manag/json_storage.dart';
import 'package:firmador_geresa/data/rutas_carpetas_docs.dart';
import 'package:firmador_geresa/services/conversor_service.dart';

class LibreOffice extends StatefulWidget {
	const LibreOffice({super.key});

	@override
	State<LibreOffice> createState() => _LibreOfficeState();
}

class _LibreOfficeState extends State<LibreOffice> {
	final ConversorService _conversor = ConversorService.instancia;

	late final TextEditingController _ctrlRuta;

	String _rutaActual = '';
	bool _editando = false;

	// ==========================================
	// INICIALIZACIÓN
	// ==========================================

	@override
	void initState() {
		super.initState();

		final rutaGuardada = JsonStorage.getJson(
			ConversorService.clave,
		);

		_rutaActual = rutaGuardada is String
			? rutaGuardada
			: rutaGuardada == null
				? rutaLibreOffice
				: '';

		_ctrlRuta = TextEditingController(
			text: _rutaActual,
		);
	}

	@override
	void dispose() {
		_ctrlRuta.dispose();
		super.dispose();
	}

	// ==========================================
	// EDITAR RUTA
	// ==========================================

	void _editarRuta() {
		setState(() {
			_ctrlRuta.text = _rutaActual;
			_editando = true;
		});
	}

	// ==========================================
	// CANCELAR EDICIÓN
	// ==========================================

	void _cancelarEdicion() {
		setState(() {
			_ctrlRuta.text = _rutaActual;
			_editando = false;
		});
	}

	// ==========================================
	// CONFIRMAR EDICIÓN
	// ==========================================

	void _confirmarEdicion() {
		setState(() {
			_rutaActual = _ctrlRuta.text.trim();
			_ctrlRuta.text = _rutaActual;
			_editando = false;
		});
	}

	// ==========================================
	// SELECCIONAR EJECUTABLE
	// ==========================================

	Future<void> _examinarRuta() async {
		final resultado = await FilePicker.platform.pickFiles(
			dialogTitle: 'Seleccionar ejecutable de LibreOffice',
			type: FileType.custom,
			allowedExtensions: ['exe'],
			allowMultiple: false,
		);

		if (!mounted || resultado == null || !_editando) return;

		final ruta = resultado.files.single.path;

		if (ruta != null) {
			setState(() {
				_ctrlRuta.text = ruta;
			});
		}
	}

	// ==========================================
	// RESTABLECER RUTA POR DEFECTO
	// ==========================================

	void _restablecerRuta() {
		setState(() {
			_rutaActual = rutaLibreOffice;
			_ctrlRuta.text = rutaLibreOffice;
			_editando = false;
		});
	}

	// ==========================================
	// GUARDAR Y COMPROBAR
	// ==========================================

	Future<void> _guardarRuta() async {
		if (_conversor.ocupado || _editando) return;

		await _conversor.guardarRuta(_rutaActual);

		if (!mounted) return;

		ScaffoldMessenger.of(context).showSnackBar(
			SnackBar(
				content: Text(
					_conversor.disponible
						? 'LibreOffice configurado correctamente.'
						: _conversor.detalle,
				),
				duration: const Duration(seconds: 3),
			),
		);
	}

	// ==========================================
	// BOTÓN ESTILO INPUT EDITABLE
	// ==========================================

	Widget _botonAccion({
		required IconData icono,
		required Color color,
		required Color fondo,
		required String tooltip,
		required VoidCallback? onPressed,
	}) {
		return SizedBox(
			width: 48,
			height: 48,
			child: IconButton(
				onPressed: onPressed,
				icon: Icon(icono, size: 22),
				color: color,
				tooltip: tooltip,
				style: IconButton.styleFrom(
					backgroundColor: fondo,
					shape: RoundedRectangleBorder(
						borderRadius: BorderRadius.circular(8),
					),
				),
			),
		);
	}

	// ==========================================
	// CAMPO EDITABLE DE RUTA
	// ==========================================

	Widget _campoRuta(bool ocupado) {
		return Row(
			crossAxisAlignment: CrossAxisAlignment.center,
			children: [
				Expanded(
					child: SizedBox(
						height: 48,
						child: TextField(
							controller: _ctrlRuta,
							readOnly: !_editando || ocupado,
							onSubmitted: (_) {
								if (_editando && !ocupado) {
									_confirmarEdicion();
								}
							},
							style: TextStyle(
								fontSize: 14,
								color: context.textDark,
							),
							decoration: InputDecoration(
								hintText: 'Ruta de soffice.exe',
								filled: true,
								fillColor: _editando
									? Colors.white
									: context.surfaceGrey,
								contentPadding: const EdgeInsets.symmetric(
									horizontal: 20,
									vertical: 14,
								),
								border: OutlineInputBorder(
									borderRadius: BorderRadius.circular(8),
									borderSide: BorderSide(
										color: context.borderColor,
									),
								),
								enabledBorder: OutlineInputBorder(
									borderRadius: BorderRadius.circular(8),
									borderSide: BorderSide(
										color: context.borderColor,
									),
								),
								focusedBorder: OutlineInputBorder(
									borderRadius: BorderRadius.circular(8),
									borderSide: BorderSide(
										color: _editando
											? context.primaryPurple
											: context.borderColor,
									),
								),
							),
						),
					),
				),

				const SizedBox(width: 12),

				if (!_editando)
					_botonAccion(
						icono: Icons.edit_rounded,
						color: context.primaryPurple,
						fondo: context.primaryPurple.withValues(alpha: 0.1),
						tooltip: 'Editar ruta',
						onPressed: ocupado ? null : _editarRuta,
					)
				else ...[
					_botonAccion(
						icono: Icons.folder_open_rounded,
						color: context.textDark,
						fondo: context.surfaceGrey,
						tooltip: 'Examinar ruta',
						onPressed: ocupado ? null : _examinarRuta,
					),

					const SizedBox(width: 8),

					_botonAccion(
						icono: Icons.close_rounded,
						color: context.errorRed,
						fondo: context.errorRed.withValues(alpha: 0.1),
						tooltip: 'Cancelar edición',
						onPressed: ocupado ? null : _cancelarEdicion,
					),

					const SizedBox(width: 8),

					_botonAccion(
						icono: Icons.check_rounded,
						color: context.primaryPurple,
						fondo: context.primaryPurple.withValues(alpha: 0.1),
						tooltip: 'Confirmar edición',
						onPressed: ocupado ? null : _confirmarEdicion,
					),
				],
			],
		);
	}

	// ==========================================
	// ESTADO DEL CONVERSOR
	// ==========================================

	Widget _estadoConversor(bool ocupado) {
		final rutaPendiente = _rutaActual != _conversor.ruta;
		final disponible = _conversor.disponible;

		final String titulo;
		final String detalle;
		final IconData icono;
		final Color color;

		if (ocupado) {
			titulo = 'Comprobando LibreOffice...';
			detalle = _conversor.detalle;
			icono = Icons.hourglass_empty_rounded;
			color = context.primaryPurple;
		} else if (rutaPendiente) {
			titulo = 'Ruta pendiente de comprobación';
			detalle = 'Guarda y comprueba la nueva ruta de LibreOffice.';
			icono = Icons.info_outline_rounded;
			color = context.primaryPurple;
		} else if (disponible) {
			titulo = 'Conversor disponible';
			detalle = _conversor.detalle;
			icono = Icons.check_circle_rounded;
			color = Colors.green;
		} else {
			titulo = 'Conversor no disponible';
			detalle = _conversor.detalle;
			icono = Icons.error_outline_rounded;
			color = context.errorRed;
		}

		return Container(
			width: double.infinity,
			padding: const EdgeInsets.all(16),
			decoration: BoxDecoration(
				color: context.surfaceGrey,
				borderRadius: BorderRadius.circular(
					context.radiusMd,
				),
				border: Border.all(
					color: context.borderColor,
				),
			),
			child: Column(
				mainAxisSize: MainAxisSize.min,
				crossAxisAlignment: CrossAxisAlignment.start,
				children: [
					Row(
						children: [
							if (ocupado)
								SizedBox(
									width: 24,
									height: 24,
									child: CircularProgressIndicator(
										strokeWidth: 2,
										color: context.primaryPurple,
									),
								)
							else
								Icon(
									icono,
									color: color,
									size: 24,
								),

							const SizedBox(width: 12),

							Expanded(
								child: Text(
									titulo,
									style: TextStyle(
										fontSize: 15,
										fontWeight: FontWeight.bold,
										color: context.textDark,
									),
								),
							),
						],
					),

					const SizedBox(height: 12),

					Text(
						detalle,
						style: TextStyle(
							fontSize: 13,
							color: context.textGrey,
						),
					),

					const SizedBox(height: 8),

					Text(
						disponible
							? 'Formatos habilitados: PDF y DOCX.'
							: 'Formatos habilitados: únicamente PDF.',
						style: TextStyle(
							fontSize: 13,
							color: context.textGrey,
						),
					),
				],
			),
		);
	}

	// ==========================================
	// INTERFAZ GRÁFICA
	// ==========================================

	@override
	Widget build(BuildContext context) {
		return ListenableBuilder(
			listenable: _conversor,
			builder: (context, _) {
				final ocupado = _conversor.ocupado;

				return Align(
					alignment: Alignment.topLeft,
					child: SingleChildScrollView(
						padding: const EdgeInsets.only(
							top: 0,
							right: 0,
							bottom: 0,
							left: 0,
						),
						child: SizedBox(
							width: double.infinity,
							child: Column(
								mainAxisSize: MainAxisSize.min,
								mainAxisAlignment: MainAxisAlignment.start,
								crossAxisAlignment: CrossAxisAlignment.start,
								children: [

									// ==========================================
									// RUTA DE LIBREOFFICE
									// ==========================================

									Text(
										'Ruta de LibreOffice',
										style: TextStyle(
											fontSize: 16,
											fontWeight: FontWeight.bold,
											color: context.textDark,
										),
									),

									const SizedBox(height: 8),

									Text(
										'Selecciona el ejecutable soffice.exe '
										'para habilitar la conversión de documentos Word a PDF.',
										style: TextStyle(
											fontSize: 14,
											color: context.textGrey,
										),
									),

									const SizedBox(height: 12),

									_campoRuta(ocupado),

									const SizedBox(height: 16),

									OutlinedButton.icon(
										onPressed: ocupado || _editando
											? null
											: _restablecerRuta,
										icon: const Icon(
											Icons.restart_alt_rounded,
										),
										label: const Text(
											'Restablecer ruta',
										),
										style: OutlinedButton.styleFrom(
											foregroundColor: context.primaryPurple,
											side: BorderSide(
												color: context.borderColor,
											),
										),
									),

									const SizedBox(height: 32),

									// ==========================================
									// ESTADO DEL CONVERSOR
									// ==========================================

									Text(
										'Estado del conversor',
										style: TextStyle(
											fontSize: 16,
											fontWeight: FontWeight.bold,
											color: context.textDark,
										),
									),

									const SizedBox(height: 12),

									_estadoConversor(ocupado),

									const SizedBox(height: 16),

									// ==========================================
									// GUARDAR Y COMPROBAR
									// ==========================================

									ElevatedButton.icon(
										onPressed: ocupado || _editando
											? null
											: _guardarRuta,
										icon: const Icon(
											Icons.save_rounded,
										),
										label: Text(
											ocupado
												? 'Comprobando...'
												: 'Guardar y comprobar',
										),
										style: ElevatedButton.styleFrom(
											backgroundColor: context.primaryPurple,
											foregroundColor: Colors.white,
										),
									),
								],
							),
						),
					),
				);
			},
		);
	}
}