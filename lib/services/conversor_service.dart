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
	static const claveMotor = 'motor_conversor';
	static const word = 'microsoft_word';
	static const libre = 'libreoffice';
	String motor = word;
	String ruta = '';
	String detalle = 'Conversor sin comprobar';
	bool disponible = false;
	bool ocupado = false;

	Future<void> inicializar() => _validar(inicial: true);
	Future<void> guardarRuta(String valor) => _validar(nuevaRuta: valor);
	Future<void> guardarMotor(String valor) => _validar(nuevoMotor: valor);
	Future<void> comprobar() => _validar(completa: true);
	Future<void> revalidar() => _validar();

	Future<void> _validar({bool inicial = false, String? nuevaRuta, String? nuevoMotor, bool completa = false}) async {
		if (ocupado) return;
		ocupado = true;
		disponible = false;
		detalle = 'Comprobando conversor...';
		notifyListeners();
		try {
			if (inicial) {
				await JsonStorage.crearStringSiNoExiste(clave, rutaLibreOffice);
				await JsonStorage.crearStringSiNoExiste(claveMotor, word);
			}
			if (nuevoMotor != null) {
				if (nuevoMotor != word && nuevoMotor != libre) throw ArgumentError('Motor inválido');
				await JsonStorage.setString(claveMotor, nuevoMotor);
			}
			if (nuevaRuta != null) await JsonStorage.setString(clave, nuevaRuta);
			final guardado = JsonStorage.getJson(claveMotor);
			motor = guardado == libre ? libre : word;
			if (guardado != motor) await JsonStorage.setString(claveMotor, motor);
			final valor = JsonStorage.getJson(clave);
			ruta = valor is String ? valor : '';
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
		} catch (e) {
			detalle = '$e';
		} finally {
			ocupado = false;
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

	Future<bool> prepararWord() async {
		if (!disponible || ocupado) return false;
		if (motor == libre && !await File(ruta).exists()) {
			registrarError('LibreOffice no encontrado.');
			return false;
		}
		return disponible && !ocupado;
	}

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
		disponible = false;
		detalle = error;
		notifyListeners();
	}
}
