import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:firmador_geresa/assets/tools/files_manag/json_storage.dart';
import 'package:firmador_geresa/data/rutas_carpetas_docs.dart';
import 'package:firmador_geresa/services/api_service.dart';

class ConversorService extends ChangeNotifier {
	static final instancia = ConversorService._();
	ConversorService._();
	static const clave = 'ruta_libreoffice';
	String ruta = '';
	String detalle = 'Conversor sin comprobar';
	bool disponible = false;
	bool ocupado = false;

	Future<Map<String, dynamic>> _peticion(String endpoint, {Map<String, dynamic>? datos, bool get = false, int segundos = 5}) async {
		final cliente = http.Client();
		try {
			final uri = Uri.parse('${ApiService.baseUrl}$endpoint');
			final respuesta = await (get ? cliente.get(uri) : cliente.post(uri, headers: {'Content-Type': 'application/json'}, body: datos == null ? null : jsonEncode(datos))).timeout(Duration(seconds: segundos));
			final json = jsonDecode(utf8.decode(respuesta.bodyBytes)) as Map<String, dynamic>;
			if (respuesta.statusCode != 200) throw Exception(json['detalle'] ?? json['detail'] ?? 'HTTP ${respuesta.statusCode}');
			return json;
		} finally {
			cliente.close();
		}
	}

	Future<void> inicializar() => _validar(inicial: true);
	Future<void> guardarRuta(String valor) => _validar(nuevaRuta: valor, completa: true);
	Future<void> comprobar() => _validar(completa: true);
	Future<void> revalidar() => _validar();

	Future<void> _validar({bool inicial = false, String? nuevaRuta, bool completa = false}) async {
		if (ocupado) return;
		ocupado = true;
		disponible = false;
		detalle = 'Comprobando LibreOffice...';
		notifyListeners();
		final reloj = Stopwatch()..start();
		try {
			if (inicial) {
				await JsonStorage.crearStringSiNoExiste(clave, rutaLibreOffice);
			}
			if (nuevaRuta != null) await JsonStorage.setString(clave, nuevaRuta);
			final valor = JsonStorage.getJson(clave);
			ruta = valor is String ? valor : '';
			if (ruta.isEmpty || !await File(ruta).exists()) throw Exception('No se encontró LibreOffice. Se requiere un PDF.');
			// soffice.com permite comprobar la salida de consola en Windows.
			final consola = File(ruta).parent.path + Platform.pathSeparator + 'soffice.com';
			final ejecutable = Platform.isWindows && await File(consola).exists() && ruta.toLowerCase().endsWith('soffice.exe') ? consola : ruta;
			final proceso = await Process.start(ejecutable, ['--headless', '--version']);
			try {
				final resultados = await Future.wait<dynamic>([proceso.exitCode, proceso.stdout.drain<void>(), proceso.stderr.drain<void>()]).timeout(const Duration(seconds: 5));
				if (resultados.first != 0) throw Exception('LibreOffice no se ejecuta correctamente.');
			} finally {
				proceso.kill();
			}
			Map<String, dynamic>? respuesta;
			for (var intento = 0; intento < (inicial ? 5 : 1); intento++) {
				try {
					respuesta = await _peticion('/conversor/configurar', datos: {'ruta': ruta});
					break;
				} catch (_) {
					if (!inicial || intento == 4) rethrow;
					await Future.delayed(const Duration(milliseconds: 500));
				}
			}
			if (respuesta?['disponible'] != true) throw Exception(respuesta?['detalle'] ?? 'Conversor no disponible');
			if (completa) {
				final prueba = await _peticion('/conversor/comprobar', segundos: 135);
				if (prueba['operativo'] != true) throw Exception(prueba['detalle'] ?? 'Falló la conversión de prueba');
			}
			disponible = true;
			detalle = completa ? 'Conversión de prueba satisfactoria' : 'Ejecutable disponible; conversión no comprobada';
		} catch (e) {
			detalle = '$e';
		} finally {
			ocupado = false;
			debugPrint('[Conversor] $detalle (${reloj.elapsedMilliseconds} ms)');
			notifyListeners();
		}
	}

	Future<bool> prepararWord() async {
		if (!disponible || ocupado) return false;
		try {
			if (!await File(ruta).exists()) throw Exception('LibreOffice no encontrado');
			final estado = await _peticion('/conversor/estado', get: true);
			if (estado['ruta'] != ruta || estado['disponible'] != true) await revalidar();
			return disponible && !ocupado;
		} catch (e) {
			registrarError('$e');
			return false;
		}
	}

	void registrarError(String error) {
		disponible = false;
		detalle = error;
		notifyListeners();
	}
}
