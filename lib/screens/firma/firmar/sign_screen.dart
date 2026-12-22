import 'package:firmador_geresa/services/conversor_service.dart';
import 'package:firmador_geresa/widgets/conversor_config.dart';
import 'package:firmador_geresa/services/anexos_service.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:firmador_geresa/assets/tools/files_manag/folder_path_nxc.dart';
import 'package:firmador_geresa/data/rutas_carpetas_docs.dart';
import 'package:firmador_geresa/screens/firma/firmar/editor/editor_firma_modal.dart';

import 'package:firmador_geresa/screens/firma/firmar/popup_firma.dart';
import 'package:firmador_geresa/widgets/file_drop_zone.dart';
import 'package:flutter/material.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';
import 'package:firmador_geresa/services/api_service.dart';

class SignScreen extends StatefulWidget {
	const SignScreen({super.key});

	@override
	State<SignScreen> createState() => _SignScreenState();
}

enum _EtapaCarga { otra, lecturaWord, conversion, dni }

class _CargaDocumento {
	final cancelacion = CancelacionConversion();
	bool reintentar = false;
}

class _SignScreenState extends State<SignScreen> {
	String _mensajeCarga = 'Procesando documento...';
	_CargaDocumento? _carga;
	_EtapaCarga _etapa = _EtapaCarga.otra;
	Timer? _avisoDemora;
	bool _demorado = false;
	bool _mostrarCarga = false;

	// Una lectura Java ya enviada puede terminar después de cancelar la
	// espera. No iniciar otra lectura desde esta pantalla hasta que termine.
	static Future<void>? _lecturaDniPendiente;

	void _mensaje(String valor, {_EtapaCarga etapa = _EtapaCarga.otra}) {
		_avisoDemora?.cancel();
		if (!mounted) return;
		setState(() {
			_mensajeCarga = valor;
			_etapa = etapa;
			_demorado = false;
		});
		final carga = _carga;
		if (carga == null || etapa == _EtapaCarga.otra) return;
		final segundos = etapa == _EtapaCarga.dni ? 5 : 15;
		_avisoDemora = Timer(Duration(seconds: segundos), () {
			if (mounted && identical(_carga, carga) && !carga.cancelacion.cancelada) {
				setState(() => _demorado = true);
			}
		});
	}

	void _cancelarCarga({bool reintentar = false}) {
		final carga = _carga;
		if (carga == null || carga.cancelacion.cancelada) return;
		_avisoDemora?.cancel();
		carga.reintentar = reintentar;
		carga.cancelacion.cancelar();
		if (mounted) setState(() {
			_mensajeCarga = reintentar ? 'Deteniendo conversión para reintentar...' : 'Cancelando...';
			_demorado = false;
		});
	}

	Future<TitularCertificado> _leerTitular(ApiService api, CancelacionConversion control) async {
		// Cancelar detiene la espera y los reintentos del cliente. La API
		// existente no expone una orden para abortar la lectura física.
		if (_lecturaDniPendiente != null) {
			_mensaje('Esperando la lectura anterior del DNIe...', etapa: _EtapaCarga.dni);
			while (_lecturaDniPendiente != null) {
				await control.esperar(_lecturaDniPendiente!);
			}
			control.comprobar();
			_mensaje('Leyendo DNIe...', etapa: _EtapaCarga.dni);
		}
		control.comprobar();
		final solicitud = api.obtenerTitular();
		final fin = solicitud.then<void>((_) {}, onError: (Object _, StackTrace __) {});
		_lecturaDniPendiente = fin;
		unawaited(fin.then<void>((_) {
			if (identical(_lecturaDniPendiente, fin)) _lecturaDniPendiente = null;
		}));
		return control.esperar(solicitud);
	}

	@override
	void dispose() {
		_avisoDemora?.cancel();
		_carga?.cancelacion.cancelar();
		super.dispose();
	}

	bool _esDocx(String nombre) => nombre.toLowerCase().endsWith('.docx');
	bool _esDocViejo(String nombre) =>
			nombre.toLowerCase().endsWith('.doc') && !_esDocx(nombre);

	Future<void> _procesarArchivo(BuildContext context, String path, String nombre) async {
		if (!mounted || !context.mounted || _carga != null) return;
		do {
			final carga = _CargaDocumento();
			setState(() {
				_carga = carga;
				_mostrarCarga = true;
				_mensajeCarga = 'Procesando documento...';
				_demorado = false;
				_etapa = _EtapaCarga.otra;
			});
			try {
				await _procesarIntento(context, path, nombre, carga);
			} on ConversionCancelada {
				// Cancelación voluntaria: volver a la pantalla sin error.
			} finally {
				_avisoDemora?.cancel();
				if (mounted) {
					setState(() {
						_carga = null;
						_mostrarCarga = false;
						_mensajeCarga = 'Procesando documento...';
						_demorado = false;
						_etapa = _EtapaCarga.otra;
					});
				}
			}
			if (!carga.reintentar || !mounted || !context.mounted) break;
		} while (true);
	}

	Future<void> _procesarIntento(
		BuildContext context, String path, String nombre, _CargaDocumento carga,
	) async {
		final control = carga.cancelacion;
		control.comprobar();
		final archivo = File(path);
		

		if (!context.mounted) return;

		if (_esDocViejo(nombre)) {
			_mostrarErrorFormatoDoc(context);
			return;
		}

		_mensaje('Leyendo documento...', etapa: _esDocx(nombre) ? _EtapaCarga.lecturaWord : _EtapaCarga.otra);

		try {
			final bytesOriginales = await control.esperar(archivo.readAsBytes());
			Uint8List bytesPdf = bytesOriginales;
			String nombreFinal = nombre;

			if (_esDocx(nombre)) {
				_mensaje('Convirtiendo documento a PDF...', etapa: _EtapaCarga.conversion);

				try {
					bytesPdf = await ConversorService.instancia.convertirWordAPdf(
						docxBytes: bytesOriginales,
						nombreArchivo: nombre,
						cancelacion: control,
					);
					control.comprobar();
				} on ConversionCancelada {
					rethrow;
				} catch (e) {
					control.comprobar();
					if (!context.mounted) return;

					_avisoDemora?.cancel();
					ConversorService.instancia.registrarError('$e');
					carga.reintentar = await _mostrarErrorConversion(context, '$e');
					return;
				}

				nombreFinal = '${nombre.substring(0, nombre.length - 5)}.pdf';
			}

			control.comprobar();
			_mensaje('Leyendo DNIe...', etapa: _EtapaCarga.dni);

			final api = ApiService();
			TitularCertificado? titular;

			int intentos = 0;
			const maxIntentos = 5;

			while (intentos < maxIntentos) {
				try {
					titular = await _leerTitular(api, control);
					break;
				} on ConversionCancelada {
					rethrow;
				} catch (e) {
					control.comprobar();
					intentos++;
					if (intentos >= maxIntentos) {
						titular = null;
						break;
					}
					await control.esperar(Future<void>.delayed(const Duration(milliseconds: 200)));
				}
			}

			control.comprobar();
			if (!context.mounted) return;

			_mensaje('Preparando documento...');
			final dataNormal = await control.esperar(DefaultAssetBundle.of(context).load('lib/assets/images/logo_firma.png'));
			if (!context.mounted) return;
			final bytesNormal = dataNormal.buffer.asUint8List();

			final dataVB = await control.esperar(DefaultAssetBundle.of(context).load('lib/assets/images/logo_vb.png'));
			final bytesVB = dataVB.buffer.asUint8List();

			if (!context.mounted) return;

			control.comprobar();
			// Hasta aquí se puede cancelar la preparación. Una vez abierto
			// el editor, se conserva íntegramente su propio flujo.
			_avisoDemora?.cancel();
			if (mounted) setState(() => _mostrarCarga = false);
			final resultadoEditor = await Navigator.of(context).push<Map<String, dynamic>>(
				MaterialPageRoute(
					builder: (_) => EditorFirmaModal(
						pdfBytes: bytesPdf,
						nombreArchivo: nombreFinal,
						imagenFirmaBytes: bytesNormal,
						imagenVistoBuenoBytes: bytesVB,
						nombreFirmante: titular?.nombre ?? '',
						dniFirmante: titular?.dni ?? '',
						rutaArchivoOriginal: path,
						wordOriginalBytes: _esDocx(nombre) ? bytesOriginales : null,
						alConfirmar: (ctx, datos) => _confirmarEditor(ctx, datos, nombreFinal),
					),
				),
			);

			if (resultadoEditor == null || !context.mounted) return;


		} on ConversionCancelada {
			rethrow;
		} catch (e) {
			control.comprobar();
			if (!context.mounted) return;

			if (_etapa == _EtapaCarga.lecturaWord && e is FileSystemException &&
					(e.osError?.errorCode == 32 || e.osError?.errorCode == 33)) {
				_avisoDemora?.cancel();
				carga.reintentar = await _mostrarErrorConversion(context, 'El documento está siendo utilizado por otro proceso. $e');
				return;
			}
			_mostrarErrorLectura(context);
		}
	}

	Future<bool> _confirmarEditor(BuildContext context, Map<String, dynamic> resultadoEditor, String nombreFinal) async {
			final pdfProcesado = resultadoEditor['pdfBytes'] as Uint8List;
			final requiereFirma = resultadoEditor['requiereFirma'] as bool;
			final anexosPendientes = (resultadoEditor['anexosPendientes'] as List?)?.cast<File>() ?? <File>[];
			final sesionAnexos = resultadoEditor['sesionAnexos'] as SesionAnexos?;
			final obtrutaNxc = obtenerRutaNextcloud();

			final imgSello = resultadoEditor['imagenSello'] as Uint8List?;
			final pagina = resultadoEditor['pagina'] as int?;
			final x = resultadoEditor['x'] as double?;
			final y = resultadoEditor['y'] as double?;
			final ancho = resultadoEditor['ancho'] as double?;
			final alto = resultadoEditor['alto'] as double?;

			final rutaDestino = requiereFirma
				? "$obtrutaNxc$firmados"
				: "$obtrutaNxc$proyectados";

			return await showDialog<bool>(
				context: context,
				barrierDismissible: false,
				builder: (_) => PopupFirma(
					hashNotasOrigen: resultadoEditor['hashNotasOrigen'] as String?,
					pdfBytes: pdfProcesado,
					docxBytes: resultadoEditor['docxBytes'] as Uint8List?,
					nombreArchivo: nombreFinal,
					rutaDestinoFinal: sesionAnexos?.destino ?? rutaDestino,
					sesionAnexos: sesionAnexos,
					esVistoBueno: !requiereFirma,
					anexosPendientes: anexosPendientes,
					imagenSello: imgSello,
					pagina: pagina,
					x: x,
					y: y,
					ancho: ancho,
					alto: alto,
				),
			) == true;
	}

	void _mostrarErrorLectura(BuildContext context) {
		showDialog(
			context: context,
			builder: (ctx) => AlertDialog(
				shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ctx.radiusLg)),
				title: Row(
					children: [
						Icon(Icons.error_outline_rounded, color: ctx.errorRed),
						const SizedBox(width: 8),
						const Text('Error de lectura'),
					],
				),
				content: const Text(
					'No se pudo preparar el documento. Comprueba el archivo y el DNIe, y vuelve a intentarlo.',
				),
				actions: [
					TextButton(
						onPressed: () => Navigator.of(ctx).pop(),
						child: const Text('Entendido'),
					),
				],
			),
		);
	}

	Future<bool> _mostrarErrorConversion(BuildContext context, String detalle) async {
		final esWord = ConversorService.instancia.motor == ConversorService.word;
		return await showDialog<bool>(
			context: context,
			builder: (ctx) => AlertDialog(
				shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ctx.radiusLg)),
				title: Row(
					children: [
						Icon(Icons.error_outline_rounded, color: ctx.errorRed),
						const SizedBox(width: 8),
						const Flexible(child: Text('No se pudo convertir el documento')),
					],
				),
				content: Text(
					'Ocurrió un problema al convertir el documento Word a PDF.\n\n$detalle'
					'${esWord ? "\n\nSi el documento está abierto en Microsoft Word, ciérrelo antes de reintentar." : ""}',
				),
				actions: [
					TextButton(
						onPressed: () => Navigator.of(ctx).pop(false),
						child: const Text('Entendido'),
					),
					if (esWord)
						TextButton(
							onPressed: () => Navigator.of(ctx).pop(true),
							child: const Text('Ya cerré el documento, reintentar'),
						),
				],
			),
		) == true;
	}

	void _mostrarErrorFormatoDoc(BuildContext context) {
		showDialog(
			context: context,
			builder: (ctx) => AlertDialog(
				shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ctx.radiusLg)),
				title: Row(
					children: [
						Icon(Icons.error_outline_rounded, color: ctx.errorRed),
						const SizedBox(width: 8),
						const Text('Formato no compatible'),
					],
				),
				content: const Text(
					'Los archivos .doc (el formato antiguo de Word) no se pueden convertir.\n\n'
					'Abre el documento en Word, guárdalo como .docx (o como PDF), y vuelve a intentarlo.',
				),
				actions: [
					TextButton(
						onPressed: () => Navigator.of(ctx).pop(),
						child: const Text('Entendido'),
					),
				],
			),
		);
	}

	// Entrada independiente: no modifica la lógica de firma.
	Future<void> _recibirDocumento(BuildContext context, String path, String nombre) async {
		final extension = nombre.toLowerCase();
		if (extension.endsWith('.pdf')) {
			await _procesarArchivo(context, path, nombre);
			return;
		}
		if (_esDocx(nombre) && ConversorService.instancia.disponible) {
			if (!context.mounted) return;
			if (ConversorService.instancia.ocupado) {
				ScaffoldMessenger.of(context).showSnackBar(
					const SnackBar(content: Text('El conversor aún está ocupado. Espere a que termine la operación anterior.')),
				);
				return;
			}
			await _procesarArchivo(context, path, nombre);
			return;
		}
		if (!context.mounted) return;
		if (_esDocViejo(nombre) && ConversorService.instancia.disponible) {
			_mostrarErrorFormatoDoc(context);
			return;
		}
		ScaffoldMessenger.of(context).showSnackBar(
			const SnackBar(content: Text('Se requiere un archivo PDF.')),
		);
	}

	Widget _panelCarga(BuildContext context) {
		final carga = _carga;
		final cancelando = carga?.cancelacion.cancelada ?? false;
		final conversionWord = _etapa == _EtapaCarga.lecturaWord ||
			(_etapa == _EtapaCarga.conversion && ConversorService.instancia.motor == ConversorService.word);
		final String aviso = conversionWord
			? 'La preparación del Word está tardando. Si el documento está abierto en Microsoft Word, ciérrelo y reintente.'
			: _etapa == _EtapaCarga.dni
				? 'La lectura del DNIe está tardando. Puede cancelar la espera.'
				: 'La conversión está tardando más de lo habitual. Puede cancelarla.';

		return Positioned.fill(
			child: ColoredBox(
				color: context.backgroundLight,
				child: Center(
					child: ConstrainedBox(
						constraints: const BoxConstraints(maxWidth: 500),
						child: SingleChildScrollView(
							padding: const EdgeInsets.all(16),
							child: Container(
								width: 500,
								padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
								decoration: BoxDecoration(
									color: context.surfaceWhite,
									borderRadius: BorderRadius.circular(context.radiusXl),
									border: Border.all(color: context.borderColor, width: 2),
								),
								child: Column(
									mainAxisSize: MainAxisSize.min,
									children: [
										CircularProgressIndicator(color: context.primaryPurple),
										const SizedBox(height: 20),
										Text(_mensajeCarga, textAlign: TextAlign.center,
											style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: context.textDark)),
										if (_demorado && !cancelando) ...[
											const SizedBox(height: 16),
											Text(aviso, textAlign: TextAlign.center, style: TextStyle(color: context.textGrey)),
											if (conversionWord) ...[
												const SizedBox(height: 12),
												TextButton(
													onPressed: () => _cancelarCarga(reintentar: true),
													child: const Text('Ya cerré el documento, reintentar', textAlign: TextAlign.center),
												),
											],
										],
										const SizedBox(height: 14),
										OutlinedButton(
											onPressed: cancelando ? null : () => _cancelarCarga(),
											child: const Text('Cancelar'),
										),
									],
								),
							),
						),
					),
				),
			),
		);
	}

	@override
	Widget build(BuildContext context) {
		return Scaffold(
			appBar: AppBar(title: const Text('Firmar Documento'), actions: [
				IconButton(tooltip: 'Configurar conversor', icon: const Icon(Icons.settings), onPressed: _carga != null ? null : () => showDialog<void>(context: context, builder: (_) => const ConversorConfig())),
			]),
			backgroundColor: context.backgroundLight,
			body: Stack(
				fit: StackFit.expand,
				children: [
					ListenableBuilder(
						listenable: ConversorService.instancia,
						builder: (context, _) => FileDropZone(
							arrastrePaginaCompleta: true,
							width: 500,
							height: 300,
							titulo: ConversorService.instancia.disponible ? 'Arrastra tu documento (PDF o Word) aquí' : 'Arrastra tu documento PDF aquí',
							subtitulo: 'o haz clic para seleccionarlo',
							tamanoMaximoMB: 15,
							mostrarFormatos: true,
							verificandoConfiguracion: ConversorService.instancia.validandoConfiguracion,
							formatosPermitidos: ConversorService.instancia.disponible ? ['docx', 'pdf'] : ['pdf'],
							mensajeProcesando: _mensajeCarga,
							onFileDropped: (path, nombre) => _recibirDocumento(context, path, nombre),
						),
					),
					if (_mostrarCarga) _panelCarga(context),
				],
			),
		);
	}
}
