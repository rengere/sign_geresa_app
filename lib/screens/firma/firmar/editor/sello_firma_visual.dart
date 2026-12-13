import 'dart:typed_data';

import 'package:firmador_geresa/screens/firma/firmar/editor/config_sello_firma.dart';
import 'package:flutter/material.dart';

class SelloFirmaVisual extends StatelessWidget {
	final bool esModoVistoBueno;
	final bool hardwareDisponible;
	final String nombreFirmante;
	final String dniFirmante;
	final String cargoSeleccionado;
	final String motivoSeleccionado;
	final String direccionOficina;
	final int totalPaginas;
	final Uint8List imagenFirmaBytes;
	final Uint8List imagenVistoBuenoBytes;
	final double anchoFirma;
	final double altoFirma;
	final double ladoImagen;
	final VoidCallback? onBusquedaManual;
	final bool buscandoManual;
	final bool cancelandoManual;

	const SelloFirmaVisual({
		super.key,
		required this.esModoVistoBueno,
		required this.hardwareDisponible,
		required this.nombreFirmante,
		required this.dniFirmante,
		required this.cargoSeleccionado,
		required this.motivoSeleccionado,
		required this.direccionOficina,
		required this.totalPaginas,
		required this.imagenFirmaBytes,
		required this.imagenVistoBuenoBytes,
		required this.anchoFirma,
		required this.altoFirma,
		required this.ladoImagen,
		this.onBusquedaManual,
		this.buscandoManual = false,
		this.cancelandoManual = false,
	});

	String _motivoVbParaSello() {
		final motivo = motivoSeleccionado.trim();
		if (motivo.isEmpty) return ConfigSelloFirma.motivoVbFallback;
		final palabras = motivo.split(RegExp(r'\s+'));
		if (palabras.length == 2) return '${palabras[0]}\n${palabras[1]}';
		return motivo;
	}

	static List<String> lineasFirma({
		required String nombre,
		required String dni,
		required String cargo,
		required String motivo,
		required int folios,
	}) {
		final ahora = DateTime.now();
		return [
			ConfigSelloFirma.labelFirmadoPor,
			nombre,
			if (cargo.isNotEmpty) cargo,
			ConfigSelloFirma.textoDni(dni),
			ConfigSelloFirma.textoFechaHoraFolios(ConfigSelloFirma.formatearFecha(ahora), ConfigSelloFirma.formatearHora(ahora), folios),
			ConfigSelloFirma.textoMotivo(motivo),
		];
	}

	static double anchoTextoFirma(double ladoImagen) => ConfigSelloFirma.anchoFirma - ladoImagen - 8;

	static Size medirFirma(List<String> lineas, double ladoImagen) {
		const estilo = TextStyle(fontSize: ConfigSelloFirma.fuenteNormal, height: ConfigSelloFirma.alturaLineaNormal, fontFamily: 'Arial', fontWeight: FontWeight.normal, letterSpacing: 0, wordSpacing: 0);
		final anchoTexto = anchoTextoFirma(ladoImagen);
		final painter = TextPainter(text: TextSpan(text: lineas.join('\n'), style: estilo), textDirection: TextDirection.ltr, textScaler: TextScaler.noScaling)..layout(maxWidth: anchoTexto);
		final altoTexto = painter.height + 4;
		painter.dispose();
		return Size(ladoImagen + 8 + anchoTexto, altoTexto > ladoImagen ? altoTexto : ladoImagen);
	}

	@override
	Widget build(BuildContext context) {
		final ahora = DateTime.now();
		final fechaStr = ConfigSelloFirma.formatearFecha(ahora);
		final horaStr = ConfigSelloFirma.formatearHora(ahora);

		final colorTexto = hardwareDisponible ? ConfigSelloFirma.colorTextoNormal : ConfigSelloFirma.colorTextoPlaceholder;
		final nombreMostrar = hardwareDisponible ? nombreFirmante : ConfigSelloFirma.placeholderNombre;
		final dniMostrar = hardwareDisponible ? dniFirmante : ConfigSelloFirma.placeholderDni;

		final estiloNormal = TextStyle(fontSize: ConfigSelloFirma.fuenteNormal, color: colorTexto, height: ConfigSelloFirma.alturaLineaNormal);

		Image _imagenFirma({double? size}) {
			final bytes = esModoVistoBueno ? imagenVistoBuenoBytes : imagenFirmaBytes;
			return Image.memory(bytes, width: size ?? ladoImagen, height: size ?? ladoImagen, fit: BoxFit.contain, filterQuality: FilterQuality.high);
		}

		if (esModoVistoBueno) {
			const double ladoSello = ConfigSelloFirma.ladoSelloVb;
			return SizedBox(
				width: anchoFirma, height: altoFirma,
				child: Align(
					alignment: Alignment.centerLeft,
					child: Container(
						width: ladoSello, height: ladoSello,
						decoration: const BoxDecoration(shape: BoxShape.circle),
						child: Stack(
							alignment: Alignment.center,
							children: [
								Positioned.fill(child: _imagenFirma()),
								Padding(
									padding: const EdgeInsets.symmetric(horizontal: 8),
									child: Column(
										mainAxisAlignment: MainAxisAlignment.center,
										crossAxisAlignment: CrossAxisAlignment.center,
										children: [
											if (direccionOficina.isNotEmpty) ...[
												Text(direccionOficina.toUpperCase(), style: const TextStyle(fontSize: ConfigSelloFirma.fuenteDireccionVb, color: Colors.black, fontWeight: FontWeight.bold, height: 1.0), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
												const SizedBox(height: 1),
											],
											Text(fechaStr, style: const TextStyle(fontSize: ConfigSelloFirma.fuenteFechaVb, color: Colors.black, height: 1.0), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
											const SizedBox(height: 2),
											Text(_motivoVbParaSello(), style: const TextStyle(fontSize: ConfigSelloFirma.fuenteMotivoVb, color: Colors.black, fontWeight: FontWeight.bold, height: ConfigSelloFirma.alturaLineaVb), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
										],
									),
								),
							],
						),
					),
				),
			);
		}

		final lineas = lineasFirma(nombre: nombreMostrar, dni: dniMostrar, cargo: cargoSeleccionado, motivo: motivoSeleccionado, folios: totalPaginas);
		final natural = medirFirma(lineas, ladoImagen);
		return SizedBox(
			width: anchoFirma,
			height: altoFirma,
			child: FittedBox(
				fit: BoxFit.contain,
				alignment: Alignment.topLeft,
				child: SizedBox(
					width: natural.width,
					child: ConstrainedBox(
						constraints: BoxConstraints(minHeight: natural.height),
						child: Row(
						crossAxisAlignment: CrossAxisAlignment.center,
						children: [
							_imagenFirma(),
							const SizedBox(width: 8),
							Expanded(
								child: (!hardwareDisponible || buscandoManual || cancelandoManual) ? Column(
									mainAxisSize: MainAxisSize.min,
									crossAxisAlignment: CrossAxisAlignment.start,
									children: [
										Row(
											crossAxisAlignment: CrossAxisAlignment.center,
											children: [
												Expanded(
													child: Column(
														mainAxisSize: MainAxisSize.min,
														crossAxisAlignment: CrossAxisAlignment.start,
														children: [
															Text(cancelandoManual ? 'Cancelando búsqueda...' : (buscandoManual ? 'Buscando DNIe...' : 'No se encontraron datos'), style: estiloNormal.copyWith(fontSize: ConfigSelloFirma.fuenteNormal * 1.3, fontWeight: FontWeight.w600)),
															const SizedBox(height: 3),
															Text(buscandoManual || cancelandoManual ? 'Esperando lectura del certificado' : 'Espere la actualización automática o inicie la búsqueda manual.', style: estiloNormal.copyWith(fontSize: ConfigSelloFirma.fuenteNormal * 1.15)),
														],
													),
												),
												if (onBusquedaManual != null) ...[
													const SizedBox(width: 4),
													IconButton.outlined(
														tooltip: buscandoManual || cancelandoManual ? 'Cancelar búsqueda' : 'Iniciar búsqueda manual',
														onPressed: cancelandoManual ? null : onBusquedaManual,
														icon: Icon(buscandoManual || cancelandoManual ? Icons.close_rounded : Icons.refresh_rounded),
														iconSize: 16,
														style: IconButton.styleFrom(
															foregroundColor: ConfigSelloFirma.colorTextoPlaceholder,
															side: BorderSide(color: ConfigSelloFirma.colorTextoPlaceholder),
															minimumSize: const Size(26, 26),
															padding: const EdgeInsets.all(4),
															tapTargetSize: MaterialTapTargetSize.shrinkWrap,
														),
													),
												],
											],
										),
									],
								) : Text(
									lineas.join('\n'),
									style: estiloNormal.copyWith(fontFamily: 'Arial', fontWeight: FontWeight.normal, letterSpacing: 0, wordSpacing: 0, inherit: false),
									textScaler: TextScaler.noScaling,
									textDirection: TextDirection.ltr,
								),
							),
						],
						),
					),
				),
			),
		);
	}
}
