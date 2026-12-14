import '../archivos/internal/notas_service.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';
import 'package:firmador_geresa/assets/tools/files_manag/json_storage.dart'; 
import '../../../services/api_service.dart';
import 'package:firmador_geresa/services/anexos_service.dart';
import 'package:firmador_geresa/services/log_service.dart';

enum _EstadoDialogoFirma { confirmarVb, pin, cargando, exito, error }

class PopupFirma extends StatefulWidget {
	final String? hashNotasOrigen;
	final Uint8List pdfBytes;
	final Uint8List? docxBytes;
	final String nombreArchivo;
	final String? rutaDestinoFinal; // Ruta final (Firmados o Proyectados)
	final bool esVistoBueno;
	final Future<void> Function()? alGuardarFirma;
	final List<File> anexosPendientes;
	final SesionAnexos? sesionAnexos;

	final Uint8List? imagenSello;
	final int? pagina;
	final double? x;
	final double? y;
	final double? ancho;
	final double? alto;

	const PopupFirma({
		super.key,
		required this.pdfBytes,
		this.hashNotasOrigen,
		this.docxBytes,
		required this.nombreArchivo,
		this.rutaDestinoFinal, // <-- Solo el destino
		this.esVistoBueno = false,
		this.alGuardarFirma,
		this.anexosPendientes = const [],
		this.sesionAnexos,
		this.imagenSello,
		this.pagina,
		this.x,
		this.y,
		this.ancho,
		this.alto,
	});

	@override
	State<PopupFirma> createState() => _PopupFirmaState();
}

class _PopupFirmaState extends State<PopupFirma> {
	final _api = ApiService();
	final _pinCtrl = TextEditingController();
	final _pinFocusNode = FocusNode();
	final _popupFocusNode = FocusNode();

	late _EstadoDialogoFirma _estado;
	String? _mensajeError;
	Uint8List? _pdfFirmado;
	bool _guardadoCompletado = false;
	bool _copiaGuardada = false;
	String? _rutaCopiaNotas;
	bool _guardandoComo = false;

	@override
	void initState() {
		super.initState();
		if (widget.esVistoBueno) {
			_estado = _EstadoDialogoFirma.confirmarVb; 
		} else {
			_estado = _EstadoDialogoFirma.pin;
			WidgetsBinding.instance.addPostFrameCallback((_) {
				if (mounted) _pinFocusNode.requestFocus();
			});
		}
	}

	Future<void> _finalizarGuardado() async {
		try {
			if (!_guardadoCompletado) {
				if (!_copiaGuardada) {
					await _guardarCopia(_pdfFirmado!);
					_copiaGuardada = true;
				}
				final hash = widget.hashNotasOrigen;
				if (hash != null && _rutaCopiaNotas != null) {
					await NotasService.vincularVersion(hash, NotasService.hashBytes(_pdfFirmado!), _rutaCopiaNotas!, widget.esVistoBueno ? 'proyectado' : 'firmado');
				}
				await _transferirAnexos();
				_guardadoCompletado = true;
			}
			if (widget.alGuardarFirma != null) {
				await widget.alGuardarFirma!();
			}
			if (mounted) setState(() => _estado = _EstadoDialogoFirma.exito);
		} catch (e) {
			if (mounted) setState(() {
				_mensajeError = 'Error al guardar el documento o sus anexos: $e';
				_estado = _EstadoDialogoFirma.error;
			});
		}
	}

	Future<void> _transferirAnexos() async {
		final sesion = widget.sesionAnexos;
		if (sesion == null) {
			if (widget.anexosPendientes.isNotEmpty) throw StateError('No existe sesión de anexos.');
			return;
		}
		await AnexosService.transferirPendientes(sesion: sesion, archivosAnexos: widget.anexosPendientes);
	}

	Future<void> _guardarCopia(Uint8List bytes) async {
		final ahora = DateTime.now();
		final timestamp = '${ahora.day.toString().padLeft(2, '0')}-${ahora.month.toString().padLeft(2, '0')}-${ahora.year}_${ahora.hour.toString().padLeft(2, '0')}-${ahora.minute.toString().padLeft(2, '0')}-${ahora.second.toString().padLeft(2, '0')}';
		final nombreBase = widget.nombreArchivo.toLowerCase().endsWith('.pdf') ? widget.nombreArchivo.substring(0, widget.nombreArchivo.length - 4) : widget.nombreArchivo;
		final nombrePdf = widget.sesionAnexos?.nombrePdf ?? '${nombreBase}_$timestamp.pdf';
		final nombreBackup = widget.docxBytes == null ? nombrePdf : '${nombrePdf.substring(0, nombrePdf.length - 4)}.docx';
		final carpetaDestino = widget.rutaDestinoFinal;
		if (carpetaDestino == null || carpetaDestino.isEmpty) {
			throw StateError('No hay destino local para el PDF principal.');
		}
		final destino = File('$carpetaDestino${Platform.pathSeparator}$nombreBackup');
		_rutaCopiaNotas = destino.path;
		try {
			if (widget.sesionAnexos != null) {
				if (await destino.exists()) {
					if (!listEquals(await destino.readAsBytes(), bytes)) throw StateError('Ya existe otro PDF con el mismo nombre.');
					return;
				}
				await destino.create(exclusive: true);
				try {
					await destino.writeAsBytes(bytes, flush: true);
				} catch (_) {
					await destino.delete();
					rethrow;
				}
			} else {
				await destino.writeAsBytes(bytes, flush: true);
			}
			debugPrint('[Firmar] Copia guardada en: ${destino.path}');
		} catch (e) {
			debugPrint('[Firmar] Error al guardar copia: $e');
			rethrow;
		}
	}

	Future<void> _firmar() async {
		if (_estado != _EstadoDialogoFirma.pin || _pinCtrl.text.isEmpty) return;
		setState(() => _estado = _EstadoDialogoFirma.cargando);
		try {
			final pdfFirmado = await _api.firmar(
				pdfBytes: widget.pdfBytes, 
				nombreArchivo: widget.nombreArchivo, 
				pin: _pinCtrl.text,
				imagenSello: widget.imagenSello,
				pagina: widget.pagina,
				x: widget.x,
				y: widget.y,
				ancho: widget.ancho,
				alto: widget.alto,
			);
			
			_pdfFirmado = pdfFirmado;
			await _finalizarGuardado();
		} catch (e) {
			setState(() {
				_mensajeError = '$e';
				_estado = _EstadoDialogoFirma.error;
			});
		} finally {
			_pinCtrl.clear();
		}
	}

	String _getSufijoConfigurado() {
		final guardado = JsonStorage.getString('firma_sufijo');
		if (guardado == null || guardado.trim().isEmpty) return 'FG';
		return guardado.trim().toUpperCase();
	}

	String _forzarNombreCorrecto(String rutaIngresada, {required String nombreFallback}) {
		String nombre = rutaIngresada.split(Platform.pathSeparator).last.trim();
		if (nombre.isEmpty) nombre = nombreFallback;
		if (nombre.toLowerCase().endsWith('.pdf')) nombre = nombre.substring(0, nombre.length - 4);
		if (nombre.toLowerCase().endsWith('.docx')) nombre = nombre.substring(0, nombre.length - 5);
		return '$nombre.${widget.docxBytes == null ? 'pdf' : 'docx'}';
	}

	Future<void> _guardarComo() async {
		if (_pdfFirmado == null || _guardandoComo) return;
		setState(() => _guardandoComo = true);
		try {
		final nombreBase = widget.nombreArchivo.toLowerCase().endsWith('.pdf')
			? widget.nombreArchivo.substring(0, widget.nombreArchivo.length - 4)
			: widget.nombreArchivo;
		final sufijo = _getSufijoConfigurado();
		final nombreSugerido = '$nombreBase[$sufijo].${widget.docxBytes == null ? 'pdf' : 'docx'}';

		final rutaDestino = await FilePicker.platform.saveFile(
			dialogTitle: 'Guardar documento',
			fileName: nombreSugerido,
			type: FileType.custom,
			allowedExtensions: [widget.docxBytes == null ? 'pdf' : 'docx'],
		);

		if (rutaDestino == null) return;

		try {
			final directorio = File(rutaDestino).parent.path;
			final nombreFinal = _forzarNombreCorrecto(rutaDestino, nombreFallback: nombreSugerido);
			final rutaFinal = '$directorio${Platform.pathSeparator}$nombreFinal';

			await File(rutaFinal).writeAsBytes(_pdfFirmado!);
			if (widget.hashNotasOrigen != null) await NotasService.vincularVersion(widget.hashNotasOrigen!, NotasService.hashBytes(_pdfFirmado!), rutaFinal, 'no_registrado');
			// Abrir exclusivamente la copia guardada manualmente.
			try {
				final resultado = await Process.run('powershell.exe', [
					'-NoProfile', '-NonInteractive', '-Command',
					r"$ErrorActionPreference = 'Stop'; Start-Process -FilePath $env:GERESA_DOCUMENTO_GUARDADO",
				], environment: {'GERESA_DOCUMENTO_GUARDADO': rutaFinal});
				if (resultado.exitCode != 0) throw StateError('No se pudo abrir el documento guardado.');
			} catch (e, stack) {
				LogService.registrar(LogOrigen.abrirDocumentoGuardado, e, stack);
				if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('El documento se guardó correctamente, pero no se pudo abrir automáticamente.')));
			}
			if (mounted) Navigator.of(context).pop(true);
		} catch (e) {
			if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
		}
		} catch (e) {
			if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
		} finally {
			if (mounted) setState(() => _guardandoComo = false);
		}
	}

	@override
	void dispose() {
		_pinCtrl.dispose();
		_pinFocusNode.dispose();
		_popupFocusNode.dispose();
		super.dispose();
	}

	@override
	Widget build(BuildContext context) {
		final content = switch (_estado) {
			_EstadoDialogoFirma.confirmarVb => _buildConfirmarVb(context),
			_EstadoDialogoFirma.pin => _buildPin(context),
			_EstadoDialogoFirma.cargando => _buildCargando(context),
			_EstadoDialogoFirma.exito => _buildExito(context),
			_EstadoDialogoFirma.error => _buildError(context),
		};

		return PopScope(
			canPop: _estado == _EstadoDialogoFirma.pin || _estado == _EstadoDialogoFirma.confirmarVb || (_estado == _EstadoDialogoFirma.error && _pdfFirmado == null),
			child: Focus(
			focusNode: _popupFocusNode,
			onFocusChange: (hasFocus) {
				if (!hasFocus) _pinFocusNode.unfocus();
			},
			child: _estado == _EstadoDialogoFirma.confirmarVb ? content : Dialog(
				shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.radiusLg)),
				backgroundColor: context.surfaceWhite,
				child: content,
			),
			),
		);
	}

	Widget _buildConfirmarVb(BuildContext context) {
		return Dialog(
			backgroundColor: context.surfaceWhite,
			surfaceTintColor: Colors.transparent,
			shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.radiusLg)),
			child: Container(width: 400, padding: const EdgeInsets.all(32), child: Column(mainAxisSize: MainAxisSize.min, children: [
				CircleAvatar(radius: 32, backgroundColor: context.primaryPurple, child: const Icon(Icons.check_rounded, color: Colors.white, size: 32)),
				const SizedBox(height: 20),
				Text('Confirmar visto bueno', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: context.textDark)),
				const SizedBox(height: 12),
				Text('¿Deseas confirmar el visto bueno del documento?', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: context.textGrey)),
				const SizedBox(height: 24),
				Row(children: [
					Expanded(child: ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: context.surfaceGrey, foregroundColor: context.textDark, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.radiusPill))), onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar'))),
					const SizedBox(width: 12),
					Expanded(child: ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: context.primaryPurple, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.radiusPill))), onPressed: () {
						if (_estado != _EstadoDialogoFirma.confirmarVb) return;
						setState(() { _pdfFirmado = widget.docxBytes ?? widget.pdfBytes; _estado = _EstadoDialogoFirma.cargando; });
						_finalizarGuardado();
					}, child: const Text('Confirmar visto bueno', textAlign: TextAlign.center))),
				]),
			])),
		);
	}

	Widget _buildPin(BuildContext context) {
		return Container(
			width: 400,
			padding: const EdgeInsets.all(32),
			child: Column(
				mainAxisSize: MainAxisSize.min,
				children: [
					Container(
						padding: const EdgeInsets.all(16),
						decoration: BoxDecoration(color: context.primaryPurple.withValues(alpha: 0.1), shape: BoxShape.circle),
						child: Icon(Icons.lock_outline_rounded, size: 32, color: context.primaryPurple),
					),
					const SizedBox(height: 24),
					Text('Ingresa tu PIN', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: context.textDark)),
					const SizedBox(height: 8),
					Text('Ingresa el PIN de tu DNIe para firmar el documento.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: context.textGrey)),
					const SizedBox(height: 24),
					TextField(
						controller: _pinCtrl,
						focusNode: _pinFocusNode,
						obscureText: true,
						autofocus: true,
						textAlign: TextAlign.center,
						style: const TextStyle(fontSize: 24, letterSpacing: 8, fontWeight: FontWeight.w600),
						decoration: InputDecoration(
							hintText: '••••••••',
							hintStyle: TextStyle(fontSize: 24, letterSpacing: 8, color: context.textLight),
							filled: true,
							fillColor: context.surfaceGrey,
							border: OutlineInputBorder(borderRadius: BorderRadius.circular(context.radiusMd), borderSide: BorderSide.none),
							enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(context.radiusMd), borderSide: BorderSide.none),
							focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(context.radiusMd), borderSide: BorderSide(color: context.primaryPurple, width: 2)),
							contentPadding: const EdgeInsets.symmetric(vertical: 20),
						),
						onSubmitted: (_) => _firmar(),
					),
					const SizedBox(height: 32),
					Row(
						children: [
							Expanded(
								child: OutlinedButton(
									onPressed: () => Navigator.of(context).pop(),
									style: OutlinedButton.styleFrom(
										backgroundColor: context.surfaceGrey,
										foregroundColor: context.textDark,
										side: BorderSide.none,
										padding: const EdgeInsets.symmetric(vertical: 16),
										shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.radiusPill)),
									),
									child: const Text('Cancelar'),
								),
							),
							const SizedBox(width: 16),
							Expanded(
								child: ElevatedButton(
									onPressed: _firmar,
									style: ElevatedButton.styleFrom(
										backgroundColor: context.primaryPurple,
										foregroundColor: Colors.white,
										elevation: 0,
										padding: const EdgeInsets.symmetric(vertical: 16),
										shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.radiusPill)),
									),
									child: const Text('Firmar'),
								),
							),
						],
					),
				],
			),
		);
	}

	Widget _buildCargando(BuildContext context) {
		return Container(
			width: 300,
			padding: const EdgeInsets.all(32),
			child: Column(
				mainAxisSize: MainAxisSize.min,
				children: [
					CircularProgressIndicator(color: context.primaryPurple),
					const SizedBox(height: 24),
					Text(widget.esVistoBueno ? 'Guardando visto bueno...' : 'Firmando documento...', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: context.textDark)),
				],
			),
		);
	}

	Widget _buildExito(BuildContext context) {
		return Container(
			width: 400,
			padding: const EdgeInsets.all(32),
			child: Column(
				mainAxisSize: MainAxisSize.min,
				children: [
					Container(
						padding: const EdgeInsets.all(16),
						decoration: BoxDecoration(color: Colors.green.withValues(alpha: 0.1), shape: BoxShape.circle),
						child: const Icon(Icons.check_circle_outline_rounded, size: 32, color: Colors.green),
					),
					const SizedBox(height: 24),
					Text('Documento procesado', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: context.textDark)),
					const SizedBox(height: 8),
					Text('El documento se procesó correctamente. Ya puedes guardarlo.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: context.textGrey)),
					const SizedBox(height: 32),
					SizedBox(
						width: double.infinity,
						child: ElevatedButton(
							onPressed: _guardandoComo ? null : _guardarComo,
							style: ElevatedButton.styleFrom(
								backgroundColor: context.primaryPurple,
								foregroundColor: Colors.white,
								elevation: 0,
								padding: const EdgeInsets.symmetric(vertical: 16),
								shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.radiusPill)),
							),
							child: const Text('Guardar documento'),
						),
					),
					const SizedBox(height: 12),
					SizedBox(
						width: double.infinity,
						child: TextButton(
							onPressed: _guardandoComo ? null : () => Navigator.of(context).pop(true),
							style: TextButton.styleFrom(foregroundColor: context.textGrey, padding: const EdgeInsets.symmetric(vertical: 16)),
							child: const Text('Cerrar'),
						),
					),
				],
			),
		);
	}

	Widget _buildError(BuildContext context) {
		return Container(
			width: 400,
			padding: const EdgeInsets.all(32),
			child: Column(
				mainAxisSize: MainAxisSize.min,
				children: [
					Container(
						padding: const EdgeInsets.all(16),
						decoration: BoxDecoration(color: context.errorRed.withValues(alpha: 0.1), shape: BoxShape.circle),
						child: Icon(Icons.error_outline_rounded, size: 32, color: context.errorRed),
					),
					const SizedBox(height: 24),
					Text('No se pudo procesar', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: context.textDark)),
					const SizedBox(height: 8),
					Text(_mensajeError ?? 'Error desconocido.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: context.textGrey)),
					const SizedBox(height: 32),
					Row(
						children: [
							Expanded(
								child: OutlinedButton(
									onPressed: _pdfFirmado != null ? null : () => Navigator.of(context).pop(false),
									style: OutlinedButton.styleFrom(
										backgroundColor: context.surfaceGrey,
										foregroundColor: context.textDark,
										side: BorderSide.none,
										padding: const EdgeInsets.symmetric(vertical: 16),
										shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.radiusPill)),
									),
									child: const Text('Cerrar'),
								),
							),
							const SizedBox(width: 16),
							Expanded(
								child: ElevatedButton(
									onPressed: () {
										if (_pdfFirmado != null) {
											setState(() => _estado = _EstadoDialogoFirma.cargando);
											_finalizarGuardado();
										} else {
											setState(() => _estado = _EstadoDialogoFirma.pin);
										}
									},
									style: ElevatedButton.styleFrom(
										backgroundColor: context.primaryPurple,
										foregroundColor: Colors.white,
										elevation: 0,
										padding: const EdgeInsets.symmetric(vertical: 16),
										shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.radiusPill)),
									),
									child: const Text('Reintentar'),
								),
							),
						],
					),
				],
			),
		);
	}
}

