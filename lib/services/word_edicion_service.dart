import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:path/path.dart' as p;

class WordEdicionService {
	// Consulta conservadora: si no se puede verificar, no habilitar la firma.
	static Future<String> estado(String ruta) async {
		try {
			final salida = await _consultar(r'''$ErrorActionPreference = 'Stop'
$path = $env:GERESA_WORD
try { $app = [Runtime.InteropServices.Marshal]::GetActiveObject('Word.Application') } catch { $app = $null }
if ($null -ne $app) {
	foreach ($doc in $app.Documents) {
		if ($doc.FullName -ieq $path) { Write-Output 'abierto'; return }
	}
}
try {
	$f = [IO.File]::Open($path, 'Open', 'ReadWrite', 'None')
	$f.Dispose()
	Write-Output 'cerrado'
} catch { Write-Output 'incierto' }
''', ruta);
			return ['abierto', 'cerrado'].contains(salida) ? salida : 'incierto';
		} catch (_) { return 'incierto'; }
	}

	static Future<String> _consultar(String script, String ruta) async {
		final proceso = await Process.start('powershell.exe', ['-NoProfile', '-NonInteractive', '-STA', '-Command', script], environment: {'GERESA_WORD': p.normalize(p.absolute(ruta))});
		try {
			final datos = await Future.wait<dynamic>([proceso.exitCode, proceso.stdout.transform(const Utf8Decoder(allowMalformed: true)).join(), proceso.stderr.transform(const Utf8Decoder(allowMalformed: true)).join()]).timeout(const Duration(seconds: 8));
			if (datos[0] != 0) throw StateError('${datos[2]}');
			return (datos[1] as String).trim();
		} finally { proceso.kill(); }
	}

	static Future<void> cerrar(String ruta, {required bool descartar}) async {
		await _consultar(r'''$ErrorActionPreference = 'Stop'
$app = [Runtime.InteropServices.Marshal]::GetActiveObject('Word.Application')
foreach ($doc in $app.Documents) {
	if ($doc.FullName -ieq $env:GERESA_WORD) {
		if ($env:GERESA_DESCARTAR -eq '1') { $doc.Close([ref]0) }
		else { $doc.Save(); $doc.Close([ref]0) }
		return
	}
}
throw 'No se pudo identificar el documento abierto.'
'''.replaceAll(r'$env:GERESA_DESCARTAR', descartar ? "'1'" : "'0'"), ruta);
	}

	static Future<void> abrir(String ruta) async {
		await _ejecutar(r'''$ErrorActionPreference = 'Stop'
$path = $env:GERESA_WORD
try { $app = [Runtime.InteropServices.Marshal]::GetActiveObject('Word.Application') } catch { $app = $null }
if ($null -ne $app) {
	foreach ($doc in $app.Documents) {
		if ($doc.FullName -ieq $path) { $app.Visible = $true; $doc.Activate(); return }
	}
}
if ($null -eq $app) { $app = New-Object -ComObject Word.Application }
$app.Visible = $true
$doc = $app.Documents.Open($path)
$doc.Activate()
''', {'GERESA_WORD': p.normalize(p.absolute(ruta))});
	}

	static Future<void> _ejecutar(String script, Map<String, String> entorno) async {
		if (!Platform.isWindows) throw StateError('Se requiere Windows y Microsoft Word.');
		final proceso = await Process.start('powershell.exe', ['-NoProfile', '-NonInteractive', '-STA', '-Command', script], environment: entorno);
		try {
			final salida = await Future.wait<dynamic>([proceso.exitCode, proceso.stdout.transform(const Utf8Decoder(allowMalformed: true)).join(), proceso.stderr.transform(const Utf8Decoder(allowMalformed: true)).join()]).timeout(const Duration(minutes: 2));
			if (salida[0] != 0) throw StateError('${salida[2]} ${salida[1]}');
		} catch (_) {
			proceso.kill();
			rethrow;
		}
	}

	static Future<Uint8List> incorporar(Uint8List original, List<Map<String, dynamic>> objetos, {required int paginas}) async {
		final dir = await Directory.systemTemp.createTemp('geresa_word_');
		try {
			final ruta = p.join(dir.path, 'documento.docx');
			await File(ruta).writeAsBytes(original, flush: true);
			final datos = <Map<String, dynamic>>[];
			for (final objeto in objetos) {
				final copia = Map<String, dynamic>.from(objeto);
				final imagen = copia.remove('imagen') as Uint8List?;
				if (imagen != null) {
					final archivo = p.join(dir.path, '${datos.length}.png');
					await File(archivo).writeAsBytes(imagen);
					copia['archivo'] = archivo;
				}
				datos.add(copia);
			}
			final json = p.join(dir.path, 'objetos.json');
			await File(json).writeAsString(jsonEncode(datos));
			await _ejecutar(r'''$ErrorActionPreference = 'Stop'
$app = $null
$doc = $null
try {
	$app = New-Object -ComObject Word.Application
	$app.Visible = $false
	$app.DisplayAlerts = 0
	$app.AutomationSecurity = 3
	$doc = $app.Documents.Open($env:GERESA_WORD, $false, $false)
	$doc.Repaginate()
	if ($doc.ComputeStatistics(2) -ne [int]$env:GERESA_PAGINAS) { throw 'La paginacion de Word no coincide con la vista previa.' }
	$items = Get-Content -LiteralPath $env:GERESA_OBJETOS -Raw -Encoding UTF8 | ConvertFrom-Json
	if (@($items | Where-Object { $_.tipo -eq 'folio' }).Count -gt 0) {
		for ($i = $doc.Shapes.Count; $i -ge 1; $i--) {
			if ($doc.Shapes.Item($i).AlternativeText -eq 'GERESA_FOLIO') { $doc.Shapes.Item($i).Delete() }
		}
	}
	foreach ($o in $items) {
		$anchor = $doc.GoTo(1, 1, [int]$o.pagina)
		$anchor.Collapse(1)
		if ($o.archivo) {
			$shape = $doc.Shapes.AddPicture($o.archivo, $false, $true, 0, 0, [single]$o.ancho, [single]$o.alto, $anchor)
		} else {
			$shape = $doc.Shapes.AddTextbox(1, 0, 0, [single]$o.ancho, [single]$o.alto, $anchor)
			$shape.Fill.Visible = 0
			$shape.Line.Visible = 0
			$shape.TextFrame.MarginLeft = 0
			$shape.TextFrame.MarginRight = 0
			$shape.TextFrame.MarginTop = 0
			$shape.TextFrame.MarginBottom = 0
			$shape.TextFrame.TextRange.Text = [string]$o.texto
			$shape.TextFrame.TextRange.Font.Name = 'Arial'
			$shape.TextFrame.TextRange.Font.Size = [single]$o.fuente
			$shape.TextFrame.TextRange.Font.Bold = $(if ($o.negrita) { -1 } else { 0 })
			$shape.TextFrame.TextRange.ParagraphFormat.SpaceAfter = 0
			$shape.TextFrame.TextRange.ParagraphFormat.SpaceBefore = 0
			if ($o.centrado) { $shape.TextFrame.TextRange.ParagraphFormat.Alignment = 1 }
		}
		$shape.WrapFormat.Type = 3
		$shape.RelativeHorizontalPosition = 1
		$shape.RelativeVerticalPosition = 1
		$shape.Left = [single]$o.x
		$shape.Top = [single]$o.y
		$shape.ZOrder(0)
		$shape.AlternativeText = $(if ($o.tipo -eq 'folio') { 'GERESA_FOLIO' } else { 'GERESA_' + $o.tipo })
		if ($o.url) { [void]$doc.Hyperlinks.Add($shape, [string]$o.url) }
	}
	$doc.Repaginate()
	if ($doc.ComputeStatistics(2) -ne [int]$env:GERESA_PAGINAS) { throw 'La insercion cambio la paginacion.' }
	$doc.Save()
} finally {
	try { if ($null -ne $doc) { $doc.Close([ref]0) } } finally { if ($null -ne $app) { $app.Quit([ref]0) } }
}
''', {'GERESA_WORD': ruta, 'GERESA_OBJETOS': json, 'GERESA_PAGINAS': '$paginas'});
			return await File(ruta).readAsBytes();
		} finally {
			try { await dir.delete(recursive: true); } catch (_) {}
		}
	}
}
