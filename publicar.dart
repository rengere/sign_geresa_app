import 'dart:io';

Future<void> main(List<String> args) async {
	try {
		final simular = args.contains('--simular');
		Directory.current = File.fromUri(Platform.script).parent;
		final archivo = File('pubspec.yaml');
		if (!archivo.existsSync() || !File('.github/workflows/release.yml').existsSync()) {
			throw StateError('No se encontro pubspec.yaml o release.yml.');
		}
		print('\nPUBLICADOR FIRMA GERESA - FLUTTER\n');
		if (simular) print('MODO SIMULACION\n');
		final original = archivo.readAsStringSync();
		final patron = RegExp(r'^version:[ \t]*(\d+)\.(\d+)\.(\d+)(?:\+(\d+))?[ \t]*(?=\r?$)', multiLine: true);
		final m = patron.firstMatch(original);
		if (m == null) throw StateError('Version de pubspec.yaml no valida.');
		final a = int.parse(m.group(1)!);
		final b = int.parse(m.group(2)!);
		final c = int.parse(m.group(3)!);
		final build = m.group(4);
		final actual = '$a.$b.$c${build == null ? '' : '+$build'}';
		final rama = await leer(['branch', '--show-current']);
		if (rama.isEmpty) throw StateError('No hay rama activa.');
		final remoto = await leer(['remote', 'get-url', 'origin']);
		print('Version actual: $actual\n');
		print('TIPO DE ACTUALIZACION\n');
		print('[1] MAJOR - Cambios incompatibles');
		print('[2] MINOR - Nuevas funcionalidades');
		print('[3] PATCH - Correccion de errores');
		final opcion = pedir('Seleccione una opcion (1/2/3): ', ['1', '2', '3']);
		final nueva = opcion == '1' ? '${a + 1}.0.0' : opcion == '2' ? '$a.${b + 1}.0' : '$a.$b.${c + 1}';
		final version = build == null ? nueva : '$nueva+${int.parse(build) + 1}';
		final tag = 'v$nueva';
		if ((await leer(['tag', '--list', tag])).isNotEmpty || (await leer(['ls-remote', '--tags', 'origin', 'refs/tags/$tag'])).isNotEmpty) {
			throw StateError('La etiqueta $tag ya existe.');
		}
		final comentario = pedir('Descripcion de los cambios: ');
		final mensaje = '$comentario ($tag)';
		print('\nRESUMEN\n');
		print('Version actual : $actual\nVersion nueva  : $version\nEtiqueta       : $tag\nRama           : $rama\nComentario     : $comentario');
		print('\nARCHIVOS PENDIENTES\n');
		print(await leer(['status', '--short']));
		if (pedir('Publicar $tag? (s/n): ', ['s', 'n']) == 'n') {
			print('Publicacion cancelada.');
			return;
		}
		if (simular) {
			print('Simulacion completada. No se modifico ni publico nada.');
			return;
		}
		print('\nPUBLICANDO\n');
		archivo.writeAsStringSync(original.replaceFirstMapped(patron, (_) => 'version: $version'));
		await git(['add', '.']);
		await git(['commit', '-m', mensaje]);
		await git(['push', 'origin', rama]);
		await git(['tag', '-a', tag, '-m', comentario]);
		await git(['push', 'origin', tag]);
		print('\nPUBLICACION ENVIADA\nEtiqueta: $tag');
		final repo = RegExp(r'github\.com[:/](.+?)(?:\.git)?$').firstMatch(remoto)?.group(1);
		if (repo != null) print('Actions: https://github.com/$repo/actions\nReleases: https://github.com/$repo/releases');
		print('GitHub Actions debe finalizar correctamente para generar la release.');
	} catch (e) {
		stderr.writeln('\nERROR: $e\nRevise git status y las etiquetas antes de reintentar.');
		exitCode = 1;
	}
}

String pedir(String texto, [List<String>? opciones]) {
	while (true) {
		stdout.write(texto);
		final entrada = stdin.readLineSync();
		if (entrada == null) throw StateError('Entrada cancelada.');
		final valor = entrada.trim();
		if (opciones == null ? valor.isNotEmpty : opciones.contains(valor.toLowerCase())) return opciones == null ? valor : valor.toLowerCase();
		print('Entrada no valida. Intente nuevamente.');
	}
}

Future<String> leer(List<String> args) async {
	final r = await Process.run('git', args);
	if (r.exitCode != 0) throw StateError('git ${args.join(' ')}: ${r.stderr}');
	return (r.stdout as String).trim();
}

Future<void> git(List<String> args) async {
	print('> git ${args.join(' ')}');
	final p = await Process.start('git', args, mode: ProcessStartMode.inheritStdio);
	if (await p.exitCode != 0) throw StateError('Fallo git ${args.first}.');
}
