import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:firmador_geresa/assets/tools/files_manag/json_storage.dart';
import 'package:firmador_geresa/data/rutas_carpetas_docs.dart';

// Control de cancelación de una única operación. No altera la configuración.
class ConversionCancelada implements Exception {
	const ConversionCancelada();
	@override
	String toString() => 'Operación cancelada.';
}

class CancelacionConversion {
	final Completer<void> _control = Completer<void>();
	bool get cancelada => _control.isCompleted;
	Future<void> get alCancelar => _control.future;

	void cancelar() {
		if (!cancelada) _control.complete();
	}

	void comprobar() {
		if (cancelada) throw const ConversionCancelada();
	}

	// El Future original conserva un manejador aunque se cancele la espera.
	Future<T> esperar<T>(Future<T> trabajo) async {
		final resultado = await Future.any<T>([
			trabajo,
			alCancelar.then<T>((_) => throw const ConversionCancelada()),
		]);
		comprobar();
		return resultado;
	}
}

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
	bool _operacionEnCurso = false;
	Future<int>? _salidaPendiente;

	void _iniciarOperacion() {
		_operacionEnCurso = true;
		ocupado = true;
	}

	void _finalizarOperacion() {
		_operacionEnCurso = false;
		// Si Windows no ha confirmado la salida del proceso auxiliar,
		// permitir volver a la interfaz pero no ejecutar otro conversor.
		ocupado = _salidaPendiente != null;
		notifyListeners();
	}

	void _vigilarSalida(Process proceso) {
		final salida = proceso.exitCode;
		_salidaPendiente = salida;
		unawaited(salida.then<void>((_) {
			if (!identical(_salidaPendiente, salida)) return;
			_salidaPendiente = null;
			if (!_operacionEnCurso) {
				ocupado = false;
				notifyListeners();
			}
		}));
	}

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
		_iniciarOperacion();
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
			validandoConfiguracion = false;
			_finalizarOperacion();
		}
	}

	// Detiene solo el proceso lanzado por este servicio. En Word se intenta
	// primero la cancelación cooperativa para que COM ejecute su finally.
	Future<void> _detenerProceso(
		Process proceso,
		Future<List<dynamic>> finalizacion, {
		File? marcaCancelacion,
		bool arbolLibreOffice = false,
	}) async {
		if (marcaCancelacion != null) {
			try { await marcaCancelacion.writeAsString('cancelar', flush: true); }
			catch (e) { debugPrint('[Conversor] No se pudo solicitar el cierre cooperativo: $e'); }
			try {
				await finalizacion.timeout(const Duration(seconds: 3));
				return;
			} catch (_) {
				// Si una llamada COM está bloqueada, el script no puede
				// comprobar la marca hasta que esa llamada vuelva.
			}
		}

		// LibreOffice se lanza con un perfil temporal propio. No se busca
		// ni se termina por nombre ninguna instancia ajena a esta operación.
		if (arbolLibreOffice && Platform.isWindows) {
			var terminado = false;
			unawaited(proceso.exitCode.then<void>((_) { terminado = true; }));
			await Future<void>.delayed(Duration.zero);
			if (!terminado) {
				try {
					await Process.run('taskkill.exe', ['/PID', '${proceso.pid}', '/T', '/F'])
						.timeout(const Duration(seconds: 3));
				} catch (e) {
					debugPrint('[Conversor] No se pudo cerrar el árbol del conversor: $e');
				}
			}
		}
		try { proceso.kill(); }
		catch (e) { debugPrint('[Conversor] No se pudo detener el proceso auxiliar: $e'); }

		try {
			await proceso.exitCode.timeout(const Duration(seconds: 3));
		} on TimeoutException {
			_vigilarSalida(proceso);
			debugPrint('[Conversor] Windows aún no confirma la salida del proceso auxiliar.');
			return;
		}
		// Los streams pueden tardar en cerrarse aunque el proceso haya salido.
		try { await finalizacion.timeout(const Duration(milliseconds: 500)); }
		catch (e) { debugPrint('[Conversor] Finalización de streams pendiente: $e'); }
	}

	Future<String> _ejecutar(String exe, List<String> args, {
		int segundos = 120,
		Map<String, String>? entorno,
		CancelacionConversion? cancelacion,
		File? marcaCancelacion,
		bool arbolLibreOffice = false,
	}) async {
		cancelacion?.comprobar();
		final proceso = await Process.start(exe, args, environment: entorno, runInShell: false);
		final finalizacion = Future.wait<dynamic>([
			proceso.exitCode,
			proceso.stdout.transform(const Utf8Decoder(allowMalformed: true)).join(),
			proceso.stderr.transform(const Utf8Decoder(allowMalformed: true)).join(),
		]);
		try {
			final espera = cancelacion == null ? finalizacion : cancelacion.esperar(finalizacion);
			final resultados = await espera.timeout(Duration(seconds: segundos));
			cancelacion?.comprobar();
			if (resultados[0] != 0) throw Exception('${resultados[2]} ${resultados[1]}');
			return resultados[1] as String;
		} on ConversionCancelada {
			await _detenerProceso(proceso, finalizacion,
				marcaCancelacion: marcaCancelacion, arbolLibreOffice: arbolLibreOffice);
			rethrow;
		} on TimeoutException {
			await _detenerProceso(proceso, finalizacion,
				marcaCancelacion: marcaCancelacion, arbolLibreOffice: arbolLibreOffice);
			cancelacion?.comprobar();
			throw Exception('El conversor superó el tiempo máximo de $segundos segundos.');
		}
	}

	Future<String> _word({
		String? origen,
		String? destino,
		CancelacionConversion? cancelacion,
		File? marcaCancelacion,
	}) async {
		if (!Platform.isWindows) throw Exception('Microsoft Word COM requiere Windows.');
		final salida = await _ejecutar('powershell.exe', [
			'-NoProfile', '-NonInteractive', '-STA', '-Command',
			r'''$ErrorActionPreference = 'Stop'
$word = $null
$doc = $null
$docs = $null
$sesionVacia = $false
$alertasOriginales = $null
$seguridadOriginal = $null
$cerrarSesion = $false
function Comprobar-Cancelacion {
	if ($env:GERESA_CANCELACION -and (Test-Path -LiteralPath $env:GERESA_CANCELACION)) {
		throw [System.OperationCanceledException]::new('Conversión cancelada.')
	}
}
try {
	Comprobar-Cancelacion
	$word = New-Object -ComObject Word.Application
	$docs = $word.Documents
	# No alterar una sesión que ya contenga documentos del usuario.
	if ($docs.Count -ne 0) {
		throw 'Word tiene documentos abiertos en la sesión de automatización. Cierre el documento y vuelva a intentar.'
	}
	$sesionVacia = $true
	$alertasOriginales = $word.DisplayAlerts
	$seguridadOriginal = $word.AutomationSecurity
	$word.Visible = $false
	$word.DisplayAlerts = 0
	$word.AutomationSecurity = 3
	$version = $word.Version
	Comprobar-Cancelacion
	if ($env:GERESA_ORIGEN) {
		$doc = $docs.Open($env:GERESA_ORIGEN, $false, $true)
		Comprobar-Cancelacion
		$doc.ExportAsFixedFormat($env:GERESA_DESTINO, 17)
		Comprobar-Cancelacion
	}
} finally {
	try {
		if ($null -ne $doc) {
			try { $doc.Close([ref]0) }
			finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($doc) }
		}
	} finally {
		try {
			if ($sesionVacia -and $null -ne $docs) {
				$cerrarSesion = ($docs.Count -eq 0)
				if (-not $cerrarSesion -and $null -ne $word) {
					# Si aparecieron documentos ajenos, restaurar las opciones
					# y no ejecutar Quit sobre esa sesión.
					if ($null -ne $alertasOriginales) { $word.DisplayAlerts = $alertasOriginales }
					if ($null -ne $seguridadOriginal) { $word.AutomationSecurity = $seguridadOriginal }
				}
			}
		} finally {
			try {
				if ($null -ne $docs) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($docs) }
			} finally {
				try {
					if ($null -ne $word) {
						try { if ($cerrarSesion) { $word.Quit([ref]0) } }
						finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($word) }
					}
				} finally {
					[GC]::Collect()
					[GC]::WaitForPendingFinalizers()
				}
			}
		}
	}
}
Write-Output $version''',
		], segundos: origen == null ? 30 : 120,
			entorno: {
				'GERESA_ORIGEN': origen ?? '',
				'GERESA_DESTINO': destino ?? '',
				'GERESA_CANCELACION': marcaCancelacion?.path ?? '',
			},
			cancelacion: cancelacion,
			marcaCancelacion: marcaCancelacion);

		if (salida.trim().isEmpty) throw Exception('Word no devolvió su versión.');
		return salida.trim();
	}

	Future<String> _ejecutableLibre() async {
		if (ruta.isEmpty || !await File(ruta).exists()) throw Exception('No se encontró LibreOffice.');
		final consola = '${File(ruta).parent.path}${Platform.pathSeparator}soffice.com';
		return Platform.isWindows && ruta.toLowerCase().endsWith('soffice.exe') && await File(consola).exists() ? consola : ruta;
	}

	Future<Uint8List> _convertir(Uint8List bytes, {
		bool prueba = false,
		CancelacionConversion? cancelacion,
	}) async {
		cancelacion?.comprobar();
		final temporal = await Directory.systemTemp.createTemp('geresa_conversion_');
		try {
			final sep = Platform.pathSeparator;
			final origen = '${temporal.path}${sep}documento.${prueba ? 'rtf' : 'docx'}';
			final destino = '${temporal.path}${sep}documento.pdf';
			final marca = File('${temporal.path}${sep}cancelar');
			await File(origen).writeAsBytes(bytes, flush: true);
			cancelacion?.comprobar();
			if (motor == word) {
				await _word(origen: origen, destino: destino,
					cancelacion: cancelacion, marcaCancelacion: marca);
			} else {
				final perfil = Directory('${temporal.path}${sep}perfil').uri.toString();
				await _ejecutar(await _ejecutableLibre(), ['-env:UserInstallation=$perfil', '--headless', '--nologo', '--nodefault', '--norestore', '--convert-to', 'pdf:writer_pdf_Export', '--outdir', temporal.path, origen],
					cancelacion: cancelacion, arbolLibreOffice: true);
			}
			cancelacion?.comprobar();
			final pdf = File(destino);
			if (!await pdf.exists()) throw Exception('No se generó el PDF.');
			final resultado = await pdf.readAsBytes();
			cancelacion?.comprobar();
			if (resultado.length < 5 || ascii.decode(resultado.take(5).toList(), allowInvalid: true) != '%PDF-') throw Exception('El archivo generado no es un PDF válido.');
			return resultado;
		} finally {
			await _limpiarTemporal(temporal);
		}
	}

	Future<void> _limpiarTemporal(Directory temporal) async {
		try {
			if (await temporal.exists()) await temporal.delete(recursive: true);
		} catch (e) {
			// El resultado ya está en memoria. El bloqueo de Windows no
			// debe invalidar la conversión ni demorar la interfaz.
			unawaited(_reintentarLimpieza(temporal, e));
		}
	}

	Future<void> _reintentarLimpieza(Directory temporal, Object error) async {
		Object ultimoError = error;
		for (final espera in const [250, 500, 1000, 2000, 5000]) {
			await Future<void>.delayed(Duration(milliseconds: espera));
			try {
				if (await temporal.exists()) await temporal.delete(recursive: true);
				return;
			} catch (e) {
				ultimoError = e;
			}
		}
		debugPrint('[Conversor] Limpieza pendiente tras reintentos: ${temporal.path}. $ultimoError');
	}

	Future<void> _pruebaConversion() async {
		await _convertir(Uint8List.fromList(ascii.encode(r'{\rtf1\ansi Prueba de conversion GERESA}')), prueba: true);
	}

	Future<bool> prepararWord() async => disponible && !ocupado;

	Future<Uint8List> convertirWordAPdf({
		required Uint8List docxBytes,
		required String nombreArchivo,
		CancelacionConversion? cancelacion,
	}) async {
		cancelacion?.comprobar();
		if (ocupado) throw StateError('El conversor aún está ocupado. Espere a que termine la operación anterior.');
		if (!disponible) throw StateError('Conversor no disponible.');
		if (!nombreArchivo.toLowerCase().endsWith('.docx')) throw ArgumentError('Se requiere DOCX.');
		_iniciarOperacion();
		notifyListeners();
		try {
			return await _convertir(docxBytes, cancelacion: cancelacion);
		} finally {
			_finalizarOperacion();
		}
	}

	void registrarError(String error) {
		// Un fallo de un documento no invalida la configuración comprobada.
		detalle = error;
		notifyListeners();
	}
}
