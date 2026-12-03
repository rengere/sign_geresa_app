import 'package:firmador_geresa/services/conversor_service.dart';
import 'package:firmador_geresa/widgets/conversor_config.dart';
import 'package:firmador_geresa/services/anexos_service.dart';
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

class _SignScreenState extends State<SignScreen> {
	String _mensajeCarga = 'Procesando documento...';
	void _mensaje(String valor) {
		if (mounted) setState(() => _mensajeCarga = valor);
	}

	bool _esDocx(String nombre) => nombre.toLowerCase().endsWith('.docx');
	bool _esDocViejo(String nombre) =>
			nombre.toLowerCase().endsWith('.doc') && !_esDocx(nombre);

	Future<void> _procesarArchivo(BuildContext context, String path, String nombre) async {
		final archivo = File(path);
		

		if (!context.mounted) return;

		if (_esDocViejo(nombre)) {
			_mostrarErrorFormatoDoc(context);
			return;
		}

		_mensaje('Leyendo documento...');

		try {
			final bytesOriginales = await archivo.readAsBytes();
			Uint8List bytesPdf = bytesOriginales;
			String nombreFinal = nombre;

			if (_esDocx(nombre)) {
				_mensaje('Convirtiendo documento a PDF...');

				try {
					bytesPdf = await ConversorService.instancia.convertirWordAPdf(
						docxBytes: bytesOriginales,
						nombreArchivo: nombre,
					);
				} catch (e) {
					if (!context.mounted) return;

					ConversorService.instancia.registrarError('$e');
					_mostrarErrorConversion(context, '$e');
					return;
				}

				nombreFinal = '${nombre.substring(0, nombre.length - 5)}.pdf';
			}

			_mensaje('Leyendo DNIe...');

			final api = ApiService();
			TitularCertificado? titular;

			int intentos = 0;
			const maxIntentos = 5;

			while (intentos < maxIntentos) {
				try {
					titular = await api.obtenerTitular();
					break;
				} catch (e) {
					intentos++;
					if (intentos >= maxIntentos) {
						titular = null;
						break;
					}
					await Future.delayed(const Duration(milliseconds: 200));
				}
			}

			if (!context.mounted) return;


			_mensaje('Preparando documento...');
			final dataNormal = await DefaultAssetBundle.of(context).load('lib/assets/images/logo_firma.png');
			final bytesNormal = dataNormal.buffer.asUint8List();

			final dataVB = await DefaultAssetBundle.of(context).load('lib/assets/images/logo_vb.png');
			final bytesVB = dataVB.buffer.asUint8List();

			if (!context.mounted) return;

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


		} catch (e) {
			if (!context.mounted) return;

			_mostrarErrorLectura(context);
		} finally {
			_mensaje('Procesando documento...');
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

	void _mostrarErrorConversion(BuildContext context, String detalle) {
		showDialog(
			context: context,
			builder: (ctx) => AlertDialog(
				shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ctx.radiusLg)),
				title: Row(
					children: [
						Icon(Icons.error_outline_rounded, color: ctx.errorRed),
						const SizedBox(width: 8),
						const Text('No se pudo convertir el documento'),
					],
				),
				content: Text(
					'Ocurrió un problema al convertir el documento Word a PDF.\n\n$detalle',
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
		if (_esDocx(nombre) && ConversorService.instancia.disponible && !ConversorService.instancia.ocupado) {
			if (context.mounted) await _procesarArchivo(context, path, nombre);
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

	@override
	Widget build(BuildContext context) {
		return Scaffold(
			appBar: AppBar(title: const Text('Firmar Documento'), actions: [
				IconButton(tooltip: 'Configurar conversor', icon: const Icon(Icons.settings), onPressed: () => showDialog<void>(context: context, builder: (_) => const ConversorConfig())),
			]),
			backgroundColor: context.backgroundLight,
			body: Align(
				alignment: const Alignment(0, -0.4),
				child: ListenableBuilder(
					listenable: ConversorService.instancia,
					builder: (context, _) => FileDropZone(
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
			),
		);
	}
}