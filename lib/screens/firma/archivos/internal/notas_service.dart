import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:firmador_geresa/assets/tools/files_manag/json_storage.dart';

class Nota {
	final String id, texto;
	final int pagina;
	final double x, y;
	final bool oculta;
	Nota({required this.id, required this.texto, required this.pagina, required this.x, required this.y, this.oculta = false});
	Map<String, dynamic> toJson() => {'id': id, 'texto': texto, 'pagina': pagina, 'x': x, 'y': y};
	factory Nota.fromJson(Map<String, dynamic> j) => Nota(id: j['id'] as String, texto: j['texto'] as String, pagina: j['pagina'] as int, x: (j['x'] as num).toDouble(), y: (j['y'] as num).toDouble(), oculta: j['oculta'] == true);
}

class NotasService {
	static final _random = Random.secure();
	static final _baselines = <String, Set<String>>{};
	static String nuevoId() => List.generate(16, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
	static String hashBytes(List<int> bytes) => sha256.convert(bytes).toString();
	static Future<String> hashArchivo(String ruta) async => (await sha256.bind(File(ruta).openRead()).first).toString();
	static String get _raiz {
		final ruta = JsonStorage.getString('ruta_nextcloud')?.trim() ?? '';
		if (ruta.isEmpty) throw StateError('Configura la carpeta Nextcloud de la oficina.');
		return ruta;
	}
	// Todas las operaciones de escritura se serializan dentro de la aplicación.
	static Future<void> _cola = Future<void>.value();
	static File _archivo() => File(p.join(_raiz, 'notes.json'));

	static Future<Map<String,dynamic>> _leer(File archivo) async {
		if (!await archivo.parent.exists()) {
			throw StateError('La carpeta Nextcloud de la oficina no existe: ${archivo.parent.path}');
		}
		if (!await archivo.exists()) {
			return {'version': 2, 'documentos': <dynamic>[]};
		}
		final j = jsonDecode(await archivo.readAsString());
		if (j is! Map<String,dynamic> || j['version'] != 2 || j['documentos'] is! List) {
			throw StateError('notes.json central inválido; no se sobrescribirá.');
		}
		return j;
	}

	static Future<void> _mutar(bool Function(List<dynamic>) aplicar) {
		final archivo = _archivo();
		final operacion = _cola.then((_) async {
			final datos = await _leer(archivo);
			if (!aplicar(datos['documentos'] as List)) return;
			// Temporal en el mismo directorio: nunca truncar el JSON original.
			final temporal = File(p.join(archivo.parent.path, '.notes-${nuevoId()}.tmp'));
			try {
				await temporal.writeAsString(const JsonEncoder.withIndent('\t').convert(datos), flush: true);
				await temporal.rename(archivo.path);
				print('[Notas] Guardado local: ${archivo.path}');
			} finally {
				if (await temporal.exists()) await temporal.delete();
			}
		});
		// Un fallo no debe bloquear las operaciones posteriores.
		_cola = operacion.then<void>((_) {}, onError: (Object error, StackTrace stack) {});
		return operacion;
	}
	static Map<String,dynamic>? _buscar(List<dynamic> docs, String hash) {
		for (final d in docs.cast<Map<String,dynamic>>()) {
			if ((d['versiones'] as Map).containsKey(hash)) return d;
		}
		return null;
	}
	static String _estado(String ruta) {
		final partes = p.split(ruta).map((s) => s.toLowerCase());
		if (partes.contains('doc firmados')) return 'firmado';
		if (partes.contains('doc proyectados')) return 'proyectado';
		return 'no_registrado';
	}
	static Map<String,dynamic> _version(String ruta, String estado) => {'nombre': p.basename(ruta), 'estado': estado};
	static Future<List<Nota>> cargarNotas(String ruta, {String? hash}) async {
		final h = hash ?? await hashArchivo(ruta);
		var datos = await _leer(_archivo());
		var doc = _buscar(datos['documentos'] as List, h);
		// Migración bajo demanda, sin borrar el JSON antiguo ni reimportar notas eliminadas.
		if (doc == null && _estado(ruta) != 'no_registrado') {
			final antiguo = File(p.join(p.dirname(ruta), 'notes.json'));
			if (await antiguo.exists()) {
				final j = jsonDecode(await antiguo.readAsString()) as Map<String,dynamic>;
				final lista = j[p.basename(ruta)];
				if (lista is List) {
					final notas = lista.cast<Map<String,dynamic>>().where((n) => n['oculta'] != true).map((n) => Nota.fromJson(n).toJson()).toList();
					await _mutar((docs) {
						if (_buscar(docs,h) != null) return false;
						docs.add({'id': nuevoId(), 'versiones': {h: _version(ruta,_estado(ruta))}, 'notas': notas});
						return true;
					});
					datos = await _leer(_archivo());
					doc = _buscar(datos['documentos'] as List,h);
				}
			}
		}
		final notas = (doc?['notas'] as List? ?? []).cast<Map<String,dynamic>>().map(Nota.fromJson).toList();
		_baselines['$_raiz|$h'] = notas.map((n) => n.id).toSet();
		return notas;
	}
	static Future<void> aplicarCambios(String ruta, String hash, {required List<Nota> agregar, required Set<String> eliminar}) async {
		await _mutar((docs) {
			var d = _buscar(docs,hash);
			if (d == null) {
				if (agregar.isEmpty) return false;
				d = {'id': nuevoId(), 'versiones': {hash: _version(ruta,_estado(ruta))}, 'notas': <dynamic>[]};
				docs.add(d);
			}
			final lista = d['notas'] as List;
			lista.removeWhere((n) => eliminar.contains(n['id']));
			for (final n in agregar) {
				if (!lista.any((v) => v['id'] == n.id)) lista.add(n.toJson());
			}
			return true;
		});
	}
	static Future<void> guardarNotas(String ruta, List<Nota> notas) async {
		final h = await hashArchivo(ruta);
		final anterior = _baselines['$_raiz|$h'];
		if (anterior == null) throw StateError('Recarga las notas antes de guardarlas.');
		final visibles = notas.where((n) => !n.oculta).toList();
		await aplicarCambios(ruta,h, agregar: visibles.where((n) => !anterior.contains(n.id)).toList(), eliminar: anterior.difference(visibles.map((n) => n.id).toSet()));
		await cargarNotas(ruta,hash:h);
	}
	static Future<void> vincularVersion(String origen, String destino, String nombre, String estado) async {
		if (origen == destino) return;
		await _mutar((docs) {
			final d = _buscar(docs,origen);
			if (d == null) return false;
			final otro = _buscar(docs,destino);
			if (otro != null && otro['id'] != d['id']) throw StateError('La versión de destino ya pertenece a otro registro de notas.');
			(d['versiones'] as Map)[destino] = _version(nombre,estado);
			return true;
		});
	}
	static Future<Map<String,bool>> hashesConNotas() async {
		final datos = await _leer(_archivo());
		return {for (final d in datos['documentos'] as List) for (final h in (d['versiones'] as Map).keys.cast<String>()) h: (d['notas'] as List).isNotEmpty};
	}
}
