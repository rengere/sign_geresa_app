import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';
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
	String get _motor => _conversor.motor;
	bool get _habilitarWord => _motor == ConversorService.word;
	bool get _habilitarLibre => _motor == ConversorService.libre;
	bool get _ocupado => _conversor.ocupado;
	bool get _comprobandoWord => _habilitarWord && _ocupado;
	bool? get _wordDisponible => _habilitarWord ? _conversor.disponible : null;
	String get _detalleWord => _habilitarWord ? _conversor.detalle : 'Motor inactivo';

	// ==========================================
	// INICIALIZACIÓN
	// ==========================================

	@override
	void initState() {
		super.initState();
		_rutaActual = _conversor.ruta;

		_ctrlRuta = TextEditingController(
			text: _rutaActual,
		);
		_conversor.addListener(_sincronizarRuta);
	}

	@override
	void dispose() {
		_conversor.removeListener(_sincronizarRuta);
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

	Future<void> _confirmarEdicion() async {
		await _guardarRuta(_ctrlRuta.text.trim());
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

	Future<void> _restablecerRuta() async {
		await _guardarRuta(rutaLibreOffice);
	}

	void _sincronizarRuta() {
		if (!mounted || _editando) return;
		_rutaActual = _conversor.ruta;
		_ctrlRuta.text = _rutaActual;
	}

	Future<void> _guardarMotor(String valor) async {
		if (_ocupado || valor == _motor) return;
		_cancelarEdicion();
		await _conversor.guardarMotor(valor);
	}

	Future<void> _guardarRuta(String valor) async {
		if (_ocupado || !_habilitarLibre) return;
		setState(() => _editando = false);
		await _conversor.guardarRuta(valor);
		if (mounted) _mensaje(_conversor.detalle);
	}

	void _mensaje(String texto) {
		ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
	}

	Future<void> _comprobarLibreOffice() async {
		if (_ocupado || _editando || !_habilitarLibre) return;
		await _conversor.comprobar();
		if (mounted) _mensaje(_conversor.detalle);
	}

	Future<void> _comprobarWord() async {
		if (_ocupado || !_habilitarWord) return;
		await _conversor.revalidar();
		if (mounted) _mensaje(_conversor.detalle);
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
						tooltip: 'Guardar ruta',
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
		final rutaPendiente = !_habilitarLibre || _rutaActual != _conversor.ruta;
		final disponible = _habilitarLibre && _conversor.disponible;

		final String titulo;
		final String detalle;
		final IconData icono;
		final Color color;

		if (!_habilitarLibre) {
			titulo = 'Motor inactivo';
			detalle = 'Selecciona LibreOffice para habilitarlo.';
			icono = Icons.info_outline_rounded;
			color = context.textGrey;
		} else if (ocupado) {
			titulo = 'Comprobando LibreOffice...';
			detalle = _conversor.detalle;
			icono = Icons.hourglass_empty_rounded;
			color = context.primaryPurple;
		} else if (rutaPendiente) {
			titulo = 'Ruta pendiente de comprobación';
			detalle = 'Comprueba la ruta guardada de LibreOffice.';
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
						disponible && !rutaPendiente
							? 'LibreOffice disponible para convertir DOCX.'
							: 'LibreOffice pendiente o no disponible.',
						style: TextStyle(
							fontSize: 13,
							color: context.textGrey,
						),
					),
				],
			),
		);
	}

	Widget _seccionMotor(bool habilitado, Widget contenido) {
		return Column(
			crossAxisAlignment: CrossAxisAlignment.start,
			children: [
				if (!habilitado) Padding(
					padding: const EdgeInsets.only(bottom: 8),
					child: Text('Motor inactivo', style: TextStyle(color: context.textGrey)),
				),
				ExcludeFocus(
					excluding: !habilitado,
					child: IgnorePointer(
						ignoring: !habilitado,
						child: Opacity(opacity: habilitado ? 1 : 0.45, child: contenido),
					),
				),
			],
		);
	}

	Widget _seccionWord() {
		return Column(
			crossAxisAlignment: CrossAxisAlignment.start,
			children: [
				Text('Microsoft Word', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: context.textDark)),
				const SizedBox(height: 8),
				Text('Detección automática mediante Word.Application. No requiere configurar una ruta.', style: TextStyle(fontSize: 14, color: context.textGrey)),
				const SizedBox(height: 12),
				Container(
					width: double.infinity,
					padding: const EdgeInsets.all(16),
					decoration: BoxDecoration(color: context.surfaceGrey, borderRadius: BorderRadius.circular(context.radiusMd), border: Border.all(color: context.borderColor)),
					child: Row(children: [
						if (_comprobandoWord) const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
						else Icon(_wordDisponible == true ? Icons.check_circle_rounded : _wordDisponible == false ? Icons.error_outline_rounded : Icons.info_outline_rounded, color: _wordDisponible == true ? Colors.green : _wordDisponible == false ? context.errorRed : context.primaryPurple),
						const SizedBox(width: 12),
						Expanded(child: Text(_detalleWord, style: TextStyle(color: context.textDark))),
					]),
				),
				const SizedBox(height: 16),
				ElevatedButton.icon(
					onPressed: _ocupado || !_habilitarWord ? null : _comprobarWord,
					icon: const Icon(Icons.check_circle_outline_rounded),
					label: Text(_comprobandoWord ? 'Comprobando...' : 'Comprobar'),
					style: ElevatedButton.styleFrom(backgroundColor: context.primaryPurple, foregroundColor: Colors.white),
				),
			],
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
				final ocupado = _ocupado;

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

									Text('Configuración de conversores', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: context.textDark)),
									const SizedBox(height: 12),
									Text('Motor de conversión preferido', style: TextStyle(fontSize: 14, color: context.textDark)),
									for (final opcion in const {
										'microsoft_word': 'Microsoft Word',
										'libreoffice': 'LibreOffice',
									}.entries)
										RadioListTile<String>(
											contentPadding: EdgeInsets.zero,
											value: opcion.key,
											groupValue: _motor,
											activeColor: context.primaryPurple,
											title: Text(opcion.value),
											onChanged: ocupado ? null : (valor) { if (valor != null) _guardarMotor(valor); },
										),
									const Divider(height: 32),
									_seccionMotor(_habilitarWord, _seccionWord()),
									const Divider(height: 32),
									_seccionMotor(_habilitarLibre, Column(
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

											_campoRuta(ocupado || !_habilitarLibre),

											const SizedBox(height: 16),

											OutlinedButton.icon(
												onPressed: ocupado || _editando || !_habilitarLibre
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

											_estadoConversor(_habilitarLibre && _conversor.ocupado),

											const SizedBox(height: 16),

											// ==========================================
											// COMPROBAR
											// ==========================================

											ElevatedButton.icon(
												onPressed: ocupado || _editando || !_habilitarLibre
													? null
													: _comprobarLibreOffice,
												icon: const Icon(
													Icons.check_circle_outline_rounded,
												),
												label: Text(
													ocupado
														? 'Comprobando...'
														: 'Comprobar',
												),
												style: ElevatedButton.styleFrom(
													backgroundColor: context.primaryPurple,
													foregroundColor: Colors.white,
												),
											),
										],
									)),
								],
							),
						),
					),
				);
			},
		);
	}
}