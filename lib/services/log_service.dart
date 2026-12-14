import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:firmador_geresa/assets/tools/files_manag/file_route.dart';

enum LogNivel { warn, error, fatal }

enum LogOrigen { flutter, dart, inicio, inicioApi, cierreApi, cierreVentana, jsonLectura, jsonEscritura, jsonInicializacion, abrirDocumentoGuardado, selectorCarpetas, configuracion }

class LogService {
	LogService._();

	static const int _limite = 5 * 1024 * 1024;
	static bool _instalado = false;
	static bool _escribiendo = false;
	static File get _activo => File('$folderPath\\firma_geresa_1.log');
	static File get _anterior => File('$folderPath\\firma_geresa_2.log');
	static final Map<String, DateTime> _recientes = {};

	// Instalar antes de inicializar los servicios de la aplicación.
	static void inicializar() {
		if (_instalado) return;
		_instalado = true;
		final anteriorFlutter = FlutterError.onError;
		FlutterError.onError = (details) {
			registrar(LogOrigen.flutter, details.exception, details.stack);
			anteriorFlutter?.call(details);
		};
		final anteriorDart = PlatformDispatcher.instance.onError;
		PlatformDispatcher.instance.onError = (error, stack) {
			registrar(LogOrigen.dart, error, stack, nivel: LogNivel.fatal);
			// Mantener el comportamiento previo de las excepciones no controladas.
			return anteriorDart?.call(error, stack) ?? false;
		};
	}

	// No almacenar mensajes arbitrarios: pueden contener PIN, rutas o tokens.
	static String _tipo(Object error) {
		if (error is FileSystemException) return 'FileSystemException (codigo SO: ${error.osError?.errorCode ?? 0})';
		if (error is FormatException) return 'FormatException';
		if (error is SocketException) return 'SocketException';
		if (error is StateError) return 'StateError';
		if (error is ArgumentError) return 'ArgumentError';
		if (error is TypeError) return 'TypeError';
		if (error is FlutterError) return 'FlutterError';
		return 'Excepcion no clasificada';
	}

	// Solo ubicaciones de código Dart del proyecto, nunca rutas del equipo,
	// argumentos, mensajes de excepción ni contenido de documentos.
	static String _traza(StackTrace? stack) {
		if (stack == null) return '';
		final patron = RegExp(r'package:firmador_geresa/[a-zA-Z0-9_/]+\.dart:\d+(?::\d+)?');
		return patron.allMatches(stack.toString()).take(30).map((m) => '\t${m.group(0)}').join('\n');
	}

	static void registrar(LogOrigen origen, Object error, StackTrace? stack, {LogNivel nivel = LogNivel.error}) {
		if (_escribiendo) return;
		_escribiendo = true;
		try {
			final ahora = DateTime.now();
			final tipo = _tipo(error);
			final traza = _traza(stack);
			final clave = '${nivel.name}|${origen.name}|$tipo|$traza';
			_recientes.removeWhere((_, fecha) => ahora.difference(fecha).inSeconds >= 30);
			// Nunca descartar un fatal. Limitar únicamente repeticiones no fatales.
			if (nivel != LogNivel.fatal && _recientes.containsKey(clave)) return;
			final entrada = '[${ahora.toIso8601String()}] [${nivel.name.toUpperCase()}] [${origen.name}] $tipo\n${traza.isEmpty ? '' : '$traza\n'}';
			final bytes = utf8.encode(entrada);
			Directory(folderPath).createSync(recursive: true);
			final activo = _activo;
			if (activo.existsSync() && activo.lengthSync() + bytes.length > _limite) {
				final anterior = _anterior;
				if (anterior.existsSync()) anterior.deleteSync();
				activo.renameSync(anterior.path);
			}
			// Escritura síncrona breve y flush: no depender de una cola al cerrar.
			activo.writeAsBytesSync(bytes, mode: FileMode.append, flush: true);
			if (nivel != LogNivel.fatal) {
				if (_recientes.length >= 256) _recientes.remove(_recientes.keys.first);
				_recientes[clave] = ahora;
			}
		} catch (_) {
			// Un fallo del registro no debe provocar otro fallo de la aplicación.
		} finally {
			_escribiendo = false;
		}
	}

	// La futura pantalla exportará esta copia, no abrirá los originales.
	static String contenidoParaExportar() {
		final partes = <String>[];
		for (final archivo in [_anterior, _activo]) {
			if (archivo.existsSync()) partes.add(archivo.readAsStringSync());
		}
		return partes.join('\n');
	}

	// Invocar únicamente tras confirmación explícita desde Diagnóstico.
	static void limpiar() {
		for (final archivo in [_anterior, _activo]) {
			if (archivo.existsSync()) archivo.deleteSync();
		}
		_recientes.clear();
	}
}
