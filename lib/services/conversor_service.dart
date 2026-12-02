import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:firmador_geresa/assets/tools/files_manag/json_storage.dart';
import 'package:firmador_geresa/data/rutas_carpetas_docs.dart';

class ConversorService extends ChangeNotifier {
	static final instancia = ConversorService._();
	ConversorService._();
	static const clave = 'ruta_libreoffice';
	static const claveValidacion = 'validacion_conversor';
	static const claveMotor = 'motor_conversor';
	static const word = 'microsoft_word';
	static const libre = 'libreoffice';
	String motor = word;
	String ruta = '';
	String detalle = 'Conversor sin comprobar';
	bool disponible = false;
	bool ocupado = false;
	bool validandoConfiguracion = false;

	// Solo recupera la configuración; no ejecuta Word ni LibreOffice.
	Future<void> inicializar() async {
		motor = JsonStorage.getJson(claveMotor) == libre ? libre : word;
		final valor = JsonStorage.getJson(clave);
		ruta = valor is String ? valor : rutaLibreOffice;
		final guardado = JsonStorage.getJson(claveValidacion);
		final coincide = guardado is Map && guardado['motor'] == motor && guardado['ruta'] == ruta;
		disponible = coincide && guardado is Map && guardado['disponible'] == true;
		detalle = coincide && guardado is Map ? (guardado['detalle']?.toString() ?? 'Conversor sin comprobar') : 'Conversor sin comprobar';
		notifyListeners();
	}

	Future<void> _guardarValidacion() => JsonStorage.setJson(claveValidacion, {
		'motor': motor,
		'ruta': ruta,
		'disponible': disponible,
		'detalle': detalle,
		'fecha': DateTime.now().toIso8601String(),
	});
	Future<void> guardarRuta(String valor) => _validar(nuevaRuta: valor, completa: true);
	Future<void> guardarMotor(String valor) => _validar(nuevoMotor: valor, completa: true);
	Future<void> comprobar() => _validar(completa: true);
	Future<void> revalidar() => _validar(completa: true);

	Future<void> _validar({String? nuevaRuta, String? nuevoMotor, bool completa = false}) async {
		if (ocupado) return;
		ocupado = true;
		validandoConfiguracion = true;
		disponible = false;
		detalle = 'Comprobando conversor...';
		notifyListeners();
		try {
			await JsonStorage.setJson(claveValidacion, null);
			await JsonStorage.crearStringSiNoExiste(clave, rutaLibreOffice);
			await JsonStorage.crearStringSiNoExiste(claveMotor, word);
			if (nuevoMotor != null) {
				if (nuevoMotor != word && nuevoMotor != libre) throw ArgumentError('Motor inválido');
				await JsonStorage.setString(claveMotor, nuevoMotor);
			}
			if (nuevaRuta != null) await JsonStorage.setString(clave, nuevaRuta);
			final guardado = JsonStorage.getJson(claveMotor);
			motor = guardado == libre ? libre : word;
			if (guardado != motor) await JsonStorage.setString(claveMotor, motor);
			final valor = JsonStorage.getJson(clave);
			ruta = valor is String ? valor : rutaLibreOffice;
			notifyListeners();
			if (motor == word) {
				final version = await _word();
				detalle = 'COM operativo. Versión: $version';
			} else {
				final exe = await _ejecutableLibre();
				final version = await _ejecutar(exe, ['--headless', '--version'], segundos: 15);
				detalle = 'LibreOffice disponible. ${version.trim()}';
			}
			if (completa) {
				await _pruebaConversion();
				detalle = 'Conversión de prueba satisfactoria. $detalle';
			}
			disponible = true;
			await _guardarValidacion();
		} catch (e) {
			disponible = false;
			detalle = '$e';
			try { await _guardarValidacion(); } catch (error) { debugPrint('[Conversor] No se pudo guardar la validación: $error'); }
		} finally {
			ocupado = false;
			validandoConfiguracion = false;
			notifyListeners();
		}
	}

	Future<String> _ejecutar(String exe, List<String> args, {int segundos = 120, Map<String, String>? entorno}) async {
		final proceso = await Process.start(exe, args, environment: entorno, runInShell: false);
		try {
			final resultados = await Future.wait<dynamic>([
				proceso.exitCode,
				proceso.stdout.transform(const Utf8Decoder(allowMalformed: true)).join(),
				proceso.stderr.transform(const Utf8Decoder(allowMalformed: true)).join(),
			]).timeout(Duration(seconds: segundos));
			if (resultados[0] != 0) throw Exception('${resultados[2]} ${resultados[1]}');
			return resultados[1] as String;
		} on TimeoutException {
			proceso.kill();
			throw Exception('El conversor superó el tiempo máximo de $segundos segundos.');
		}
	}

	Future<String> _word({String? origen, String? destino}) async {
		if (!Platform.isWindows) throw Exception('Microsoft Word COM requiere Windows.');
		final salida = await _ejecutar('powershell.exe', [
			'-NoProfile', '-NonInteractive', '-STA', '-Command',
			r'''$ErrorActionPreference = 'Stop'
$word = $null
$doc = $null
$docs = $null
try {
	$word = New-Object -ComObject Word.Application
	$word.Visible = $false
	$word.DisplayAlerts = 0
	$word.AutomationSecurity = 3
	$version = $word.Version
	if ($env:GERESA_ORIGEN) {
		$docs = $word.Documents
		$doc = $docs.Open($env:GERESA_ORIGEN, $false, $true)
		$doc.ExportAsFixedFormat($env:GERESA_DESTINO, 17)
	}
} finally {
	try {
		if ($null -ne $doc) {
			try { $doc.Close([ref]0) }
			finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($doc) }
		}
	} finally {
		if ($null -ne $docs) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($docs) }
		if ($null -ne $word) {
			try { $word.Quit([ref]0) }
			finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($word) }
		}
	}
}
Write-Output $version''',
		], segundos: origen == null ? 30 : 120, entorno: {'GERESA_ORIGEN': origen ?? '', 'GERESA_DESTINO': destino ?? ''});
		if (salida.trim().isEmpty) throw Exception('Word no devolvió su versión.');
		return salida.trim();
	}

	Future<String> _ejecutableLibre() async {
		if (ruta.isEmpty || !await File(ruta).exists()) throw Exception('No se encontró LibreOffice.');
		final consola = '${File(ruta).parent.path}${Platform.pathSeparator}soffice.com';
		return Platform.isWindows && ruta.toLowerCase().endsWith('soffice.exe') && await File(consola).exists() ? consola : ruta;
	}

	Future<Uint8List> _convertir(Uint8List bytes, {bool prueba = false}) async {
		final temporal = await Directory.systemTemp.createTemp('geresa_conversion_');
		try {
			final sep = Platform.pathSeparator;
			final origen = '${temporal.path}${sep}documento.${prueba ? 'rtf' : 'docx'}';
			final destino = '${temporal.path}${sep}documento.pdf';
			await File(origen).writeAsBytes(bytes, flush: true);
			if (motor == word) {
				await _word(origen: origen, destino: destino);
			} else {
				final perfil = Directory('${temporal.path}${sep}perfil').uri.toString();
				await _ejecutar(await _ejecutableLibre(), ['-env:UserInstallation=$perfil', '--headless', '--nologo', '--nodefault', '--norestore', '--convert-to', 'pdf:writer_pdf_Export', '--outdir', temporal.path, origen]);
			}
			final pdf = File(destino);
			if (!await pdf.exists()) throw Exception('No se generó el PDF.');
			final resultado = await pdf.readAsBytes();
			if (resultado.length < 5 || ascii.decode(resultado.take(5).toList(), allowInvalid: true) != '%PDF-') throw Exception('El archivo generado no es un PDF válido.');
			return resultado;
		} finally {
			try { await temporal.delete(recursive: true); } catch (e) { debugPrint('[Conversor] Limpieza pendiente: $e'); }
		}
	}

	Future<void> _pruebaConversion() async {
		await _convertir(Uint8List.fromList(ascii.encode(r'{\rtf1\ansi Prueba de conversion GERESA}')), prueba: true);
	}

	Future<bool> prepararWord() async => disponible && !ocupado;

	Future<Uint8List> convertirWordAPdf({required Uint8List docxBytes, required String nombreArchivo}) async {
		if (ocupado || !disponible) throw StateError('Conversor no disponible.');
		if (!nombreArchivo.toLowerCase().endsWith('.docx')) throw ArgumentError('Se requiere DOCX.');
		ocupado = true;
		notifyListeners();
		try {
			return await _convertir(docxBytes);
		} finally {
			ocupado = false;
			notifyListeners();
		}
	}

	void registrarError(String error) {
		// Un fallo de un documento no invalida la configuración comprobada.
		detalle = error;
		notifyListeners();
	}
}
