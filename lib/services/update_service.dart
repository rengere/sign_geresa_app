import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:firmador_geresa/data/github.dart';
import 'package:firmador_geresa/services/signer_service.dart';

class ActualizacionModulo {
	final bool criptografico;
	final String actual, nueva, zip, hash, notas;
	final int tamano;
	const ActualizacionModulo(this.criptografico, this.actual, this.nueva, this.zip, this.hash, this.notas, {this.tamano = 0});
	String get nombre => criptografico ? 'Módulo criptográfico' : 'Módulo de interfaz';
}

class UpdateService {
	static String get base => p.dirname(Platform.resolvedExecutable);
	static List<int> _version(String s) {
		final m = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:\+\d+)?$').firstMatch(s.trim());
		if (m == null) throw FormatException('Versión no reconocida: $s');
		return [for (var i = 1; i <= 3; i++) int.parse(m.group(i)!)];
	}
	static bool _mayor(String a, String b) {
		final x = _version(a), y = _version(b);
		for (var i = 0; i < 3; i++) { if (x[i] != y[i]) return x[i] > y[i]; }
		return false;
	}
	static Future<ActualizacionModulo?> _consultar(bool api, String actual) async {
		final repo = api ? '$githubUsuarioApi/$githubRepoApi' : '$githubUsuario/$githubRepo';
		final nombre = api ? 'firmador-api.zip' : 'firmador-windows.zip';
		final r = await http.get(Uri.parse('https://api.github.com/repos/$repo/releases/latest'), headers: {'Accept':'application/vnd.github+json','User-Agent':'firmador-geresa-updater'}).timeout(const Duration(seconds: 15));
		if (r.statusCode != 200) throw HttpException('Consulta de $repo: ${r.statusCode}');
		final d = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String,dynamic>;
		final tag = (d['tag_name'] as String).replaceFirst(RegExp(r'^v'), '');
		if (!_mayor(tag, actual)) return null;
		String asset(String n) {
			for (final a in d['assets'] as List) {
				if (a['name'] == n) {
					final url = a['browser_download_url'] as String;
					if (!url.startsWith('https://github.com/$repo/releases/download/')) throw StateError('URL no válida');
					return url;
				}
			}
			throw StateError('Falta $n en $repo');
		}
		final archivos = d['assets'] as List;
		final datosZip = archivos.firstWhere((a) => a['name'] == nombre);
		return ActualizacionModulo(api, actual, tag, asset(nombre), asset('$nombre.sha256'), d['body'] as String? ?? '', tamano: datosZip['size'] as int? ?? 0);
	}
	static Future<String> versionInterfaz() async => (await PackageInfo.fromPlatform()).version;
	static Future<String> versionCriptografica() async {
		final cfg = await File(p.join(base,'signer','api','app','FirmadorAPI.cfg')).readAsString();
		final m = RegExp(r'^java-options=-Djpackage\.app-version=(\d+\.\d+(?:\.\d+)?)\s*$', multiLine: true).firstMatch(cfg);
		if (m == null) throw StateError('No se conoce la versión del módulo criptográfico');
		final version = m.group(1)!;
		return version.split('.').length == 2 ? '$version.0' : version;
	}
	static Future<List<ActualizacionModulo>> revisar() async {
		if (kDebugMode || !Platform.isWindows) return [];
		final resultados = <ActualizacionModulo>[];
		for (final api in [false,true]) {
			try {
				final actual = api ? await versionCriptografica() : await versionInterfaz();
				final info = await _consultar(api, actual);
				if (info != null) resultados.add(info);
			} catch (e) { debugPrint('[Actualización] $e'); }
		}
		return resultados;
	}
	static Future<void> instalar(List<ActualizacionModulo> modulos, void Function(String,double?) progreso) async {
		if (kDebugMode || modulos.isEmpty) throw StateError('Actualización no disponible');
		final tmp = await Directory(base).createTemp('.geresa-update-');
		final cliente = http.Client();
		var entregado = false;
		var apiDetenida = false;
		
		try {
			final plan = <Map<String,dynamic>>[];
			for (final m in modulos) {
				final id = m.criptografico ? 'api' : 'ui';
				final hash = await cliente.get(Uri.parse(m.hash)).timeout(const Duration(seconds: 30));
				final esperado = hash.body.trim();
				if (hash.statusCode != 200 || !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(esperado)) throw StateError('SHA256 inválido: ${m.nombre}');
				final archivo = File(p.join(tmp.path,'$id.zip'));
				final r = await cliente.send(http.Request('GET',Uri.parse(m.zip))).timeout(const Duration(seconds: 30));
				if (r.statusCode != 200) throw HttpException('Descarga: ${r.statusCode}');
				final sink = archivo.openWrite();
				var bytes = 0;
				final total = m.tamano > 0 ? m.tamano : (r.contentLength ?? 0);
				progreso('Descargando ${m.nombre}', total > 0 ? 0.0 : null);
				try {
					await for (final chunk in r.stream.timeout(const Duration(seconds: 60))) {
						sink.add(chunk); bytes += chunk.length;
						progreso('Descargando ${m.nombre}', total > 0 ? (bytes/total).clamp(0.0,1.0).toDouble() : null);
					}
				} finally { await sink.close(); }
				if (total > 0 && bytes != total) throw StateError('Descarga incompleta: ${m.nombre}');
				plan.add({'id':id,'hash':esperado,'version':m.nueva});
			}
			final script = File(p.join(tmp.path,'actualizar.ps1'));
			await script.writeAsString(_script);
			await File(p.join(tmp.path,'plan.json')).writeAsString(jsonEncode({'base':base,'pid':pid,'exe':Platform.resolvedExecutable,'modulos':plan}));
			progreso('Verificando y preparando archivos',null);
			final args = ['-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',script.path];
			final prep = await Process.run('powershell.exe',[...args,'-Preparar']).timeout(const Duration(minutes: 5));
			if (prep.exitCode != 0) throw StateError('No se pudo preparar la actualización: ${prep.stderr}');
			progreso('Iniciando instalador', null);
			// El instalador confirma su inicio antes de detener la API o cerrar Flutter.
			final lanzador = await File(p.join(tmp.path,'lanzar.ps1')).writeAsString(_lanzador);
			final lanzamiento = await Process.start(
				'powershell.exe',
				['-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',lanzador.path],
				mode: ProcessStartMode.normal,
			);
			// Drenar ambas salidas sin esperar su cierre: el hijo puede heredar los pipes.
			lanzamiento.stdout.drain<void>().ignore();
			lanzamiento.stderr.drain<void>().ignore();
			final listo = File(p.join(tmp.path,'listo.flag'));
			final limite = DateTime.now().add(const Duration(seconds: 20));
			while (!await listo.exists()) {
				if (DateTime.now().isAfter(limite)) throw StateError('El instalador no confirmó su inicio. Registro: ${tmp.path}');
				await Future<void>.delayed(const Duration(milliseconds: 200));
			}
			apiDetenida = true;
			await SignerService.stop();
			progreso('Reiniciando aplicación', null);
			await File(p.join(tmp.path,'continuar.flag')).writeAsString('ok', flush:true);
			// Dar tiempo al proceso independiente para confirmar la autorización.
			final recibido = File(p.join(tmp.path,'recibido.flag'));
			final espera = DateTime.now().add(const Duration(seconds: 10));
			while (!await recibido.exists()) {
				if (DateTime.now().isAfter(espera)) throw StateError('El instalador no confirmó la autorización. Registro: ${tmp.path}');
				await Future<void>.delayed(const Duration(milliseconds: 200));
			}
			entregado = true;
			exit(0);
		} catch (_) {
			try { await File(p.join(tmp.path,'cancelar.flag')).writeAsString('cancelar', flush:true); } catch (_) {}
			if (apiDetenida) await SignerService.start();
			rethrow;
		} finally {
			cliente.close();
			if (!entregado) debugPrint('[Actualización] Archivos de diagnóstico: ${tmp.path}');
		}
	}
	static const _lanzador = r'''
$ErrorActionPreference = 'Stop'
try {
	$exe = Join-Path $PSHOME 'powershell.exe'
	$script = Join-Path $PSScriptRoot 'actualizar.ps1'
	$argumentos = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $script + '"'
	$proceso = Start-Process -FilePath $exe -ArgumentList $argumentos -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -RedirectStandardOutput (Join-Path $PSScriptRoot 'instalador.stdout.log') -RedirectStandardError (Join-Path $PSScriptRoot 'instalador.stderr.log') -PassThru
	('PID instalador: ' + $proceso.Id) | Set-Content -LiteralPath (Join-Path $PSScriptRoot 'lanzamiento.log')
} catch {
	$_ | Out-String | Add-Content -LiteralPath (Join-Path $PSScriptRoot 'lanzamiento.log')
	exit 1
}
''';
	static const _script = r'''
param([switch]$Preparar)
$ErrorActionPreference = 'Stop'
$plan = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'plan.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$base = $plan.base
$log = Join-Path $PSScriptRoot 'actualizacion.log'
if ($Preparar) {
	foreach ($m in $plan.modulos) {
		$zip = Join-Path $PSScriptRoot ($m.id + '.zip')
		if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $m.hash) { throw 'SHA256 incorrecto' }
		$dest = Join-Path $PSScriptRoot $m.id
		Expand-Archive -LiteralPath $zip -DestinationPath $dest
		if ($m.id -eq 'api') {
			foreach ($f in @('FirmadorAPI.exe','app/FirmadorAPI.cfg','app/firmador-signer.jar','runtime/bin/server/jvm.dll')) {
				if (!(Test-Path -LiteralPath (Join-Path $dest $f) -PathType Leaf)) { throw "Falta $f" }
			}
			$cfg = Get-Content -LiteralPath (Join-Path $dest 'app/FirmadorAPI.cfg')
			if ($cfg -notcontains ('java-options=-Djpackage.app-version=' + $m.version)) { throw 'Version criptografica incorrecta' }
		} else {
			foreach ($f in @('firmador_geresa.exe','flutter_windows.dll','data/flutter_assets')) {
				if (!(Test-Path -LiteralPath (Join-Path $dest $f))) { throw "Falta $f" }
			}
		}
	}
	exit 0
}
'Instalador iniciado.' | Set-Content -LiteralPath $log
$cambios = New-Object System.Collections.ArrayList
function Reemplazar($origen,$destino) {
	$respaldo = Join-Path $PSScriptRoot ('backup-' + $cambios.Count)
	$registro = [pscustomobject]@{ destino=$destino; respaldo=$respaldo; guardado=$false; instalado=$false }
	[void]$cambios.Add($registro)
	if (Test-Path -LiteralPath $destino) {
		Move-Item -LiteralPath $destino -Destination $respaldo
		$registro.guardado = $true
	}
	Move-Item -LiteralPath $origen -Destination $destino
	$registro.instalado = $true
}
try {
	$cancelar = Join-Path $PSScriptRoot 'cancelar.flag'
	$continuar = Join-Path $PSScriptRoot 'continuar.flag'
	New-Item -ItemType File -Path (Join-Path $PSScriptRoot 'listo.flag') -Force | Out-Null
	$limite = (Get-Date).AddSeconds(60)
	while (!(Test-Path -LiteralPath $continuar)) {
		if ((Test-Path -LiteralPath $cancelar) -or (Get-Date) -gt $limite) { throw 'Instalacion no autorizada' }
		Start-Sleep -Milliseconds 200
	}
	'Autorizacion recibida.' | Add-Content -LiteralPath $log
	New-Item -ItemType File -Path (Join-Path $PSScriptRoot 'recibido.flag') -Force | Out-Null
	$proceso = Get-Process -Id $plan.pid -ErrorAction SilentlyContinue
	if ($proceso) { Wait-Process -Id $plan.pid -Timeout 60 }
	if (Test-Path -LiteralPath $cancelar) { throw 'Instalacion cancelada' }
	'Proceso anterior cerrado.' | Add-Content -LiteralPath $log
	Start-Sleep -Seconds 2
	foreach ($m in $plan.modulos) {
		('Instalando ' + $m.id) | Add-Content -LiteralPath $log
		$src = Join-Path $PSScriptRoot $m.id
		if ($m.id -eq 'api') {
			Reemplazar $src (Join-Path $base 'signer/api')
		} else {
			foreach ($item in Get-ChildItem -LiteralPath $src -Force) {
				if ($item.Name -eq 'data' -or $item.Name -eq 'firmador_geresa.exe' -or $item.Extension -eq '.dll') {
					Reemplazar $item.FullName (Join-Path $base $item.Name)
				}
			}
		}
	}
	$reiniciado = Start-Process -FilePath $plan.exe -WorkingDirectory $base -PassThru
	'Actualizacion aplicada. Verificando reinicio.' | Add-Content -LiteralPath $log
} catch {
	$_ | Out-String | Add-Content -LiteralPath $log
	$restaurado = $true
	for ($i=$cambios.Count-1; $i -ge 0; $i--) {
		$c = $cambios[$i]
		try {
			if ($c.instalado) { Remove-Item -LiteralPath $c.destino -Recurse -Force }
			if ($c.guardado) { Move-Item -LiteralPath $c.respaldo -Destination $c.destino }
		} catch { $restaurado = $false; $_ | Out-String | Add-Content -LiteralPath $log }
	}
	if ($restaurado -and $cambios.Count -gt 0) { Start-Process -FilePath $plan.exe -WorkingDirectory $base }
	Add-Type -AssemblyName System.Windows.Forms
	[void][System.Windows.Forms.MessageBox]::Show("No se pudo actualizar. Registro: $log",'Firma GERESA')
	exit 1
}

# La limpieza queda fuera del bloque de instalacion y restauracion.
# Si falla, no se revierte una actualizacion aplicada.
try {
	$limiteReinicio = (Get-Date).AddSeconds(60)
	$estableDesde = $null
	$confirmado = $false
	while ((Get-Date) -lt $limiteReinicio) {
		$reiniciado.Refresh()
		if ($reiniciado.HasExited) { break }
		if ($reiniciado.MainWindowHandle -ne [IntPtr]::Zero -and $reiniciado.Responding) {
			if ($null -eq $estableDesde) { $estableDesde = Get-Date }
			if (((Get-Date) - $estableDesde).TotalSeconds -ge 10) { $confirmado = $true; break }
		} else { $estableDesde = $null }
		Start-Sleep -Milliseconds 500
	}
	if (!$confirmado) { throw 'Reinicio no confirmado; se conservan los respaldos.' }
	'Reinicio confirmado. Programando limpieza.' | Add-Content -LiteralPath $log
	# Ejecutar desde fuera de la carpeta temporal y esperar al instalador.
	$limpieza = @'
$ErrorActionPreference = 'Stop'
$carpeta = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__CARPETA__'))
$base = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__BASE__'))
$carpeta = [IO.Path]::GetFullPath($carpeta)
$base = [IO.Path]::GetFullPath($base).TrimEnd('\')
if ([IO.Path]::GetDirectoryName($carpeta) -ne $base -or [IO.Path]::GetFileName($carpeta) -notmatch '^\.geresa-update-[a-zA-Z0-9]+$') { exit 1 }
$instalador = Get-Process -Id __PID__ -ErrorAction SilentlyContinue
if ($instalador) { if (!$instalador.WaitForExit(60000)) { exit 1 } }
for ($i = 0; $i -lt 30; $i++) {
	try {
		if (!(Test-Path -LiteralPath $carpeta)) { exit 0 }
		$item = Get-Item -LiteralPath $carpeta -Force
		if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { exit 1 }
		Remove-Item -LiteralPath $carpeta -Recurse -Force -ErrorAction Stop
		exit 0
	} catch { Start-Sleep -Seconds 2 }
}
exit 1
'@
	$limpieza = $limpieza.Replace('__CARPETA__', [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($PSScriptRoot))).Replace('__BASE__', [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($base))).Replace('__PID__', [string]$PID)
	$codificado = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($limpieza))
	Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList ('-NoProfile -NonInteractive -EncodedCommand ' + $codificado) -WorkingDirectory $base -WindowStyle Hidden
} catch {
	try { ('Limpieza omitida: ' + $_.Exception.Message) | Add-Content -LiteralPath $log } catch {}
}

''';
}
