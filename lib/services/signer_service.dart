import 'dart:io';
import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;
import 'package:flutter/services.dart';

class SignerService {
	static const _channel = MethodChannel('geresa/signer_lifecycle');
	static bool _started = false;
	static Future<void>? _starting;
	static Future<void>? _stopping;

	static Future<void> start() {
		if (_started) return Future.value();
		return _starting ??= _start().whenComplete(() => _starting = null);
	}

	static Future<void> _start() async {
		if (kDebugMode) {
			await _validarApiDesarrollo();
			_started = true;
			debugPrint('[SignerService] Debug: utilizando API externa en 8426.');
			return;
		}
		final base = p.dirname(Platform.resolvedExecutable);
		final path = p.join(base, 'signer', 'api', 'FirmadorAPI.exe');
		if (!await File(path).exists()) {
			throw StateError('No se encontró la API: $path');
		}
		try {
			await _channel.invokeMethod<void>('start', path);
			final deadline = DateTime.now().add(const Duration(seconds: 20));
			while (DateTime.now().isBefore(deadline)) {
				final state = await _channel.invokeMethod<int>('state');
				if (state == 1) {
					_started = true;
					debugPrint('[SignerService] API propia escuchando en 8426.');
					return;
				}
				if (state == 2) throw StateError('Puerto 8426 ocupado por un proceso ajeno a esta instancia.');
				await Future<void>.delayed(const Duration(milliseconds: 250));
			}
			throw StateError('La API no inició en 20 segundos.');
		} catch (_) {
			await _channel.invokeMethod<void>('stop');
			rethrow;
		}
	}

	static Future<void> _validarApiDesarrollo() async {
		final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
		try {
			final request = await client.getUrl(Uri.parse('http://127.0.0.1:8426/lector/estado')).timeout(const Duration(seconds: 5));
			final response = await request.close().timeout(const Duration(seconds: 5));
			final body = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 5));
			final data = jsonDecode(body);
			if (response.statusCode != 200 || data is! Map || data['detectado'] is! bool) {
				throw StateError('Respuesta inesperada de la API.');
			}
		} catch (e) {
			throw StateError('No se pudo validar la API de desarrollo en 127.0.0.1:8426. Inicia java -jar target/firmador-signer.jar. Detalle: $e');
		} finally {
			client.close(force: true);
		}
	}

	static Future<void> stop() {
		return _stopping ??= _stop().whenComplete(() => _stopping = null);
	}

	static Future<void> _stop() async {
		if (kDebugMode) {
			_started = false;
			debugPrint('[SignerService] Debug: API externa permanece activa.');
			return;
		}
		try {
			await _channel.invokeMethod<void>('stop').timeout(const Duration(seconds: 3));
			debugPrint('[SignerService] Job de la API cerrado.');
		} finally {
			_started = false;
		}
	}
}
