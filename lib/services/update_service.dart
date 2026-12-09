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
	const ActualizacionModulo(this.criptografico, this.actual, this.nueva, this.zip, this.hash, this.notas);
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
		return ActualizacionModulo(api, actual, tag, asset(nombre), asset('$nombre.sha256'), d['body'] as String? ?? '');
	}
	static Future<List<ActualizacionModulo>> revisar() async {
		if (kDebugMode || !Platform.isWindows) return [];
		final resultados = <ActualizacionModulo>[];
		for (final api in [false,true]) {
			try {
				var actual = (await PackageInfo.fromPlatform()).version;
				if (api) {
					final cfg = await File(p.join(base,'signer','api','app','FirmadorAPI.cfg')).readAsString();
					final m = RegExp(r'^java-options=-Djpackage\.app-version=(\d+\.\d+(?:\.\d+)?)\s*$', multiLine: true).firstMatch(cfg);
					if (m == null) throw StateError('No se conoce la versión del módulo criptográfico');
					actual = m.group(1)!;
					if (actual.split('.').length == 2) actual += '.0';
				}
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
				try {
					await for (final chunk in r.stream.timeout(const Duration(seconds: 60))) {
						sink.add(chunk); bytes += chunk.length;
						progreso('Descargando ${m.nombre}', (r.contentLength ?? 0)>0 ? (bytes/r.contentLength!).clamp(0.0,1.0).toDouble() : null);
					}
				} finally { await sink.close(); }
				plan.add({'id':id,'hash':esperado,'version':m.nueva});
			}
			final script = File(p.join(tmp.path,'actualizar.ps1'));
			await script.writeAsString(_script);
			await File(p.join(tmp.path,'plan.json')).writeAsString(jsonEncode({'base':base,'pid':pid,'exe':Platform.resolvedExecutable,'modulos':plan}));
			progreso('Verificando y preparando archivos',null);
			final args = ['-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',script.path];
			final prep = await Process.run('powershell.exe',[...args,'-Preparar']).timeout(const Duration(minutes: 5));
			if (prep.exitCode != 0) throw StateError('No se pudo preparar la actualización: ${prep.stderr}');
			await SignerService.stop();
			try {
				await Process.start('powershell.exe',args,mode:ProcessStartMode.detached,workingDirectory:tmp.path);
				entregado = true;
			} catch (_) { await SignerService.start(); rethrow; }
			exit(0);
		} finally {
			cliente.close();
			if (!entregado) { try { await tmp.delete(recursive:true); } catch (_) {} }
		}
	}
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
	$proceso = Get-Process -Id $plan.pid -ErrorAction SilentlyContinue
	if ($proceso) { Wait-Process -Id $plan.pid -Timeout 60 }
	Start-Sleep -Seconds 2
	foreach ($m in $plan.modulos) {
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
	Start-Process -FilePath $plan.exe -WorkingDirectory $base
	'Actualizacion aplicada. Respaldos conservados.' | Set-Content -LiteralPath $log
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
	if ($restaurado) { Start-Process -FilePath $plan.exe -WorkingDirectory $base }
	Add-Type -AssemblyName System.Windows.Forms
	[void][System.Windows.Forms.MessageBox]::Show("No se pudo actualizar. Registro: $log",'Firma GERESA')
	exit 1
}
''';
}
