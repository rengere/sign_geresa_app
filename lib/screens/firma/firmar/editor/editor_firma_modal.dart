import 'boton_recortar.dart';
import 'package:flutter/services.dart';
import 'recortar_documento_modal.dart';
import 'notas_flotante.dart';
import 'boton_imprimir.dart';
import 'boton_abrir_externo.dart';
import '../../archivos/internal/notas_service.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firmador_geresa/services/word_edicion_service.dart';
import 'package:firmador_geresa/services/conversor_service.dart';
import 'dart:io';
import 'visor_anexo.dart';
import 'bloqueo_word.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:firmador_geresa/assets/tools/files_manag/folder_path_nxc.dart';
import 'package:firmador_geresa/data/motivo_firma.dart';
import 'package:firmador_geresa/data/rutas_carpetas_docs.dart';
import 'package:firmador_geresa/screens/firma/firmar/editor/boton_zoom.dart';
import 'texto_documento_visual.dart';
import 'formato_texto_panel.dart';
import 'guardar_modificacion.dart';
import 'package:firmador_geresa/screens/firma/firmar/editor/documento_referencial.dart' show DocumentoReferencial;
import 'package:firmador_geresa/screens/firma/firmar/editor/documentos_ref_slider.dart';
import 'package:firmador_geresa/screens/firma/firmar/editor/anexos_slider.dart';
import 'package:firmador_geresa/screens/firma/firmar/editor/qr_visual.dart';
import 'package:firmador_geresa/screens/firma/firmar/editor/sello_firma_visual.dart';
import 'package:firmador_geresa/services/anexos_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:image/image.dart' as img;
import 'package:file_picker/file_picker.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';
import 'package:firmador_geresa/assets/tools/files_manag/json_storage.dart';
import 'package:firmador_geresa/services/api_service.dart';
import 'package:firmador_geresa/screens/firma/firmar/editor/detector_dnie_service.dart';
import 'package:firmador_geresa/screens/firma/firmar/editor/config_sello_firma.dart';
import 'package:path/path.dart' as p;

class _ArrastreCorrelativo {
	final String valor;
	const _ArrastreCorrelativo(this.valor);
}

class _ArrastreQr {
	final String url;
	const _ArrastreQr(this.url);
}

enum PosicionFirma { arribaIzquierda, arribaCentro, arribaDerecha, abajoIzquierda, abajoCentro, abajoDerecha }

class EditorFirmaModal extends StatefulWidget {
	final Uint8List pdfBytes;
	final String nombreArchivo;
	final Uint8List imagenFirmaBytes;
	final Uint8List imagenVistoBuenoBytes;
	final String nombreFirmante;
	final String dniFirmante;
	final Future<bool> Function(BuildContext, Map<String, dynamic>)? alConfirmar;
	final Uint8List? wordOriginalBytes;
	final String? rutaArchivoOriginal; // <-- NUEVO PARÁMETRO

	const EditorFirmaModal({
		super.key,
		required this.pdfBytes,
		required this.nombreArchivo,
		required this.imagenFirmaBytes,
		required this.imagenVistoBuenoBytes,
		required this.nombreFirmante,
		required this.dniFirmante,
		this.alConfirmar,
		this.rutaArchivoOriginal,
		this.wordOriginalBytes,
	});

	@override
	State<EditorFirmaModal> createState() => _EditorFirmaModalState();
}

enum _PanelLateral { ninguno, referenciales, anexos }

class _EditorFirmaModalState extends State<EditorFirmaModal> {
	String? _hashNotas;
	bool _mostrarNotas = false;
	bool _guardandoNota = false;
	bool _cargandoNotas = true;
	List<Nota> _notas = [];
	final TextEditingController _notaCtrl = TextEditingController();

	Future<void> _cargarNotas() async {
		final ruta = _rutaNotas;
		if (ruta == null) { if (mounted) setState(() => _cargandoNotas = false); return; }
		try {
			final hash = _hashNotas ?? NotasService.hashBytes(_recortado ? _pdfBase : (_wordGuardado ?? widget.wordOriginalBytes ?? widget.pdfBytes));
			final notas = await NotasService.cargarNotas(ruta, hash: hash);
			if (mounted) setState(() { _hashNotas = hash; _notas = notas; _cargandoNotas = false; });
		} catch (e) {
			if (mounted) {
				setState(() => _cargandoNotas = false);
				ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudieron cargar notas: $e')));
			}
		}
	}

	Future<void> _guardarNotas(List<Nota> notas, {bool limpiar = false}) async {
		final ruta = _rutaNotas;
		final hash = _hashNotas;
		if (ruta == null || hash == null || _guardandoNota || _cargandoNotas) return;
		setState(() => _guardandoNota = true);
		try {
			final anteriores = _notas.map((n) => n.id).toSet();
			await NotasService.aplicarCambios(ruta, hash, agregar: notas.where((n) => !anteriores.contains(n.id)).toList(), eliminar: anteriores.difference(notas.map((n) => n.id).toSet()));
			final actualizadas = await NotasService.cargarNotas(ruta, hash: hash);
			if (mounted) setState(() { _notas = actualizadas; if (limpiar) _notaCtrl.clear(); });
		} catch (e) {
			if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error al guardar notas: $e')));
		} finally {
			if (mounted) setState(() => _guardandoNota = false);
		}
	}

	void _alSoltarNota(DragTargetDetails<Nota> details) {
		if (_bloqueoWord || _procesando || !_pdfController.isReady || _guardandoNota) return;
		final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
		if (box == null) return;
		final local = box.globalToLocal(details.offset + const Offset(16, 16));
		final doc = MatrixUtils.transformPoint(Matrix4.inverted(_pdfController.value), local);
		final layouts = _pdfController.layout.pageLayouts;
		for (int i = 0; i < layouts.length; i++) {
			final rect = layouts[i];
			if (!rect.contains(doc)) continue;
			_guardarNotas([..._notas, Nota(id: NotasService.nuevoId(), texto: details.data.texto, pagina: i + 1, x: (doc.dx - rect.left) / rect.width, y: (doc.dy - rect.top) / rect.height)], limpiar: true);
			break;
		}
	}

	void _ocultarNota(Nota nota) {
		_guardarNotas(_notas.where((n) => n.id != nota.id).toList());
	}

	_PanelLateral _panelLateral = _PanelLateral.ninguno;
	File? _anexoSeleccionado;
	final List<File> _anexosPendientes = [];
	SesionAnexos? _sesionAnexos;
	bool _reinicioPendiente = false;
	bool _preparandoEnlace = false;
	final PdfViewerController _pdfController = PdfViewerController();
	final GlobalKey _stackKey = GlobalKey();
	final GlobalKey _selloKey = GlobalKey();
	final GlobalKey _qrKey = GlobalKey();

	final TextEditingController _paginaCtrl = TextEditingController(text: '1');
	final TextEditingController _correlativoCtrl = TextEditingController(text: '');
	final FocusNode _textoFocus = FocusNode();
	final FocusNode _textoDocumentoFocus = FocusNode(debugLabel: 'Texto colocado en PDF', skipTraversal: true);

	final DetectorDnieService _detector = DetectorDnieService();
	bool _hardwareDisponible = false;
	String _nombreFirmante = '';
	String _dniFirmante = '';

	bool _esModoVistoBueno = false;
	bool _vbTodas = false;
	final Map<int, List<Offset>> _vbPosiciones = {};
	Offset? _vbReferencia;
	static const double _ladoVb = ConfigSelloFirma.ladoSelloVb;
	bool get _hayVb => _vbTodas ? _vbReferencia != null : _vbPosiciones.values.any((lista) => lista.isNotEmpty);

	Offset _limitarVb(Offset pos, int pagina) {
		final size = _tamanos[pagina - 1];
		return Offset(pos.dx.clamp(0.0, math.max(0.0, 1 - _ladoVb / size.width)).toDouble(), pos.dy.clamp(0.0, math.max(0.0, 1 - _ladoVb / size.height)).toDouble());
	}

	List<Offset> _vistosEnPagina(int pagina) {
		if (_vbTodas) return _vbReferencia == null ? [] : [_limitarVb(_vbReferencia!, pagina)];
		return _vbPosiciones[pagina] ?? [];
	}

	void _reiniciarVb() {
		_vbPosiciones.clear();
		_vbReferencia = null;
	}

	Widget _selloVb() => SelloFirmaVisual(
		esModoVistoBueno: true, hardwareDisponible: _hardwareDisponible,
		nombreFirmante: _nombreFirmante, dniFirmante: _dniFirmante,
		cargoSeleccionado: _cargoSeleccionado ?? '', motivoSeleccionado: _motivoSeleccionado,
		direccionOficina: _siglaVbSeleccionada ?? '', totalPaginas: _totalPaginas,
		imagenFirmaBytes: widget.imagenFirmaBytes, imagenVistoBuenoBytes: widget.imagenVistoBuenoBytes,
		anchoFirma: _ladoVb, altoFirma: _ladoVb, ladoImagen: _lado,
	);
	Uint8List? _pdfAntesRecorte;
	bool get _recortado => _pdfAntesRecorte != null;
	String? get _rutaNotas => !_recortado ? widget.rutaArchivoOriginal : p.join(Directory.systemTemp.path, '${p.basenameWithoutExtension(widget.nombreArchivo)}_recortado.pdf');
	bool get _puedeRecortar => !_procesando && !_bloqueoWord && !_actualizandoWord && !_consultandoWord && !_guardandoNota && !_cargandoNotas && !_cargandoAnexos && !_reinicioPendiente && !_documentoYaFirmado && _anexoSeleccionado == null && _referenciales.isEmpty && _tamanos.isNotEmpty;

	Future<void> _recortarDocumento() async {
		if (!_puedeRecortar) return;
		setState(() => _procesando = true);
		try {
			// Verificación estricta: no recortar si la API no confirma ausencia de firmas.
			final verificacion = await ApiService().verificar(pdfBytes: _pdfBase, nombreArchivo: '${p.basenameWithoutExtension(widget.nombreArchivo)}.pdf');
			if (!mounted) return;
			final firmas = verificacion['firmas'];
			if (firmas is! List || firmas.isNotEmpty) throw StateError('No se puede recortar un documento firmado o no verificado.');
			if (_esWord && (await WordEdicionService.estado(widget.rutaArchivoOriginal!) != 'cerrado' || !listEquals(_wordGuardado, await File(widget.rutaArchivoOriginal!).readAsBytes()))) {
				throw StateError('Cierra Word y espera que se actualice la vista previa.');
			}
			if (!mounted) return;
			int? totalOriginal;
			if (_pdfAntesRecorte != null) {
				final original = sf.PdfDocument(inputBytes: _pdfAntesRecorte!);
				try { totalOriginal = original.pages.count; } finally { original.dispose(); }
			}
			final resultado = await showDialog<({bool desdeOriginal, Set<int> paginas})>(
				context: context,
				barrierDismissible: false,
				builder: (_) => RecortarDocumentoModal(bytes: _pdfBase, total: _totalPaginas, recortado: _recortado, bytesOriginales: _pdfAntesRecorte, totalOriginal: totalOriginal),
			);
			if (!mounted || resultado == null) return;
			final restaurar = resultado.desdeOriginal && resultado.paginas.length == totalOriginal;
			final fuente = resultado.desdeOriginal ? _pdfAntesRecorte! : _pdfBase;
			final bytes = restaurar ? fuente : await generarPdfRecortado(fuente, resultado.paginas);
			final doc = sf.PdfDocument(inputBytes: bytes);
			late List<Size> tamanos;
			try { tamanos = [for (int i = 0; i < doc.pages.count; i++) doc.pages[i].size]; } finally { doc.dispose(); }
			if (!mounted) return;
			setState(() {
				_pdfAntesRecorte = restaurar ? null : (_pdfAntesRecorte ?? _pdfBase);
				_pdfBase = bytes;
				_documentoUnido = bytes;
				_revisionVista++;
				_totalPaginas = tamanos.length;
				_tamanos = tamanos;
				_paginaFirma = 1;
				_paginaCtrl.text = '1';
				_posicionPorcentual = null;
				_posicionCorrelativo = null;
				_posicionQr = null;
				_reiniciarVb();
				_convertirVbAPdf = true;
				_hashNotas = null;
				_notas = [];
				_cargandoNotas = true;
				if (restaurar && _esWord) _estadoWord = 'incierto';
			});
			await _cargarNotas();
		} catch (e) {
			if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo recortar: $e')));
		} finally {
			if (mounted) {
				setState(() => _procesando = false);
				if (_esWord) await _vigilarEstadoWord();
			}
		}
	}

	bool _procesando = false;
	bool get _esWord => !_recortado && widget.wordOriginalBytes != null && widget.rutaArchivoOriginal != null;
	Uint8List? _wordGuardado;
	Timer? _vigilarWord;
	bool _actualizandoWord = false;
	String _estadoWord = 'incierto';
	bool _consultandoWord = false;
	bool _abriendoWord = false;
	bool _cerrandoWord = false;
	bool get _bloqueoWord => _esWord && (_estadoWord != 'cerrado' || _abriendoWord || _cerrandoWord || _wordDesactualizado);

	Future<void> _vigilarEstadoWord() async {
		if (!mounted || !_esWord || _consultandoWord || _abriendoWord || _cerrandoWord || _procesando) return;
		_consultandoWord = true;
		try {
			final estado = await WordEdicionService.estado(widget.rutaArchivoOriginal!);
			if (!mounted || _abriendoWord || _cerrandoWord || _procesando) return;
			// Mantener el bloqueo hasta comprobar la ultima version guardada.
			if (estado != 'cerrado' && mounted) setState(() => _estadoWord = estado);
			await _actualizarWord();
			if (mounted) setState(() => _estadoWord = estado);
		} finally { _consultandoWord = false; }
	}

	Future<void> _forzarCierreWord() async {
		if (_cerrandoWord || _abriendoWord || _procesando) return;
		setState(() => _cerrandoWord = true);
		try {
			await mostrarCierreWord(context, widget.rutaArchivoOriginal!);
		} finally {
			if (mounted) {
				setState(() { _cerrandoWord = false; _estadoWord = 'incierto'; });
				await _vigilarEstadoWord();
			}
		}
	}

	bool _wordDesactualizado = false;
	int _revisionVista = 0;
	late Uint8List _pdfBase;

	Future<void> _editarWord() async {
		if (_documentoYaFirmado || _abriendoWord || _cerrandoWord || _procesando) return;
		setState(() { _abriendoWord = true; _estadoWord = 'incierto'; });
		try { await WordEdicionService.abrir(widget.rutaArchivoOriginal!); }
		catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
		finally {
			if (mounted) { setState(() => _abriendoWord = false); await _vigilarEstadoWord(); }
		}
	}

	Future<void> _actualizarWord() async {
		if (!mounted || !_esWord || _procesando || _actualizandoWord || _cargandoAnexos || _documentoYaFirmado) return;
		_actualizandoWord = true;
		try {
			final archivo = File(widget.rutaArchivoOriginal!);
			final bytes = await archivo.readAsBytes();
			if (listEquals(bytes, _wordGuardado)) { if (mounted && _wordDesactualizado) setState(() => _wordDesactualizado = false); return; }
			if (!mounted) return;
			setState(() => _wordDesactualizado = true);
			if (_referenciales.isNotEmpty) return;
			final pdf = await ConversorService.instancia.convertirWordAPdf(docxBytes: bytes, nombreArchivo: archivo.path);
			if (!mounted || !listEquals(bytes, await archivo.readAsBytes())) return;
			if (!mounted) return;
			final hashAnterior = _hashNotas;
			final hashNuevo = NotasService.hashBytes(bytes);
			if (hashAnterior != null && hashAnterior != hashNuevo) {
				try {
					await NotasService.vincularVersion(hashAnterior, hashNuevo, archivo.path, 'no_registrado');
					_hashNotas = hashNuevo;
				} catch (e) {
					if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo vincular la nueva versión de las notas: $e')));
				}
			}
			final doc = sf.PdfDocument(inputBytes: pdf);
			final total = doc.pages.count;
			doc.dispose();
			setState(() {
				if (_paginaTexto > total) _posicionCorrelativo = null;
				if (_paginaFirma > total) {
					_paginaFirma = total;
					_paginaCtrl.text = '$total';
					_posicionPorcentual = null;
					_posicionCorrelativo = null;
					_posicionQr = null;
				}
				_vbPosiciones.removeWhere((pagina, _) => pagina > total);
				_wordGuardado = bytes;
				_pdfBase = pdf;
				_documentoUnido = pdf;
				_revisionVista++;
				_wordDesactualizado = false;
			});
			ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Word actualizado. Revisa las posiciones de las herramientas.')));
		} catch (e) {
			if (mounted && !_wordDesactualizado) setState(() => _wordDesactualizado = true);
		} finally {
			_actualizandoWord = false;
			if (mounted) setState(() {});
		}
	}

	bool _foliarDocumento = false;
	bool _convertirVbAPdf = true;
	bool _documentoYaFirmado = true;
	bool _verificandoFirmas = true;
	bool _textoExpandido = false;
	bool get _hayTexto => !_documentoYaFirmado && _posicionCorrelativo != null && _correlativoCtrl.text.trim().isNotEmpty;
	bool get _haySello => _esModoVistoBueno ? _hayVb : _posicionPorcentual != null;
	bool get _soloTexto => _hayTexto && !_haySello;

	FormatoTextoDocumento _formatoTexto = const FormatoTextoDocumento();
	bool _errorVerificacionFirmas = false;
	Offset? _posicionCorrelativo;
	int _paginaTexto = 1;

	Size _medidasFirma([int? pagina]) {
		final natural = SelloFirmaVisual.medirFirma(SelloFirmaVisual.lineasFirma(
			nombre: _hardwareDisponible ? _nombreFirmante : ConfigSelloFirma.placeholderNombre,
			dni: _hardwareDisponible ? _dniFirmante : ConfigSelloFirma.placeholderDni,
			cargo: _cargoSeleccionado ?? '', motivo: _motivoSeleccionado, folios: _totalPaginas,
		), _lado);
		final indice = (pagina ?? _paginaFirma) - 1;
		if (indice < 0 || indice >= _tamanos.length) return natural;
		final s = _tamanos[indice];
		final factor = math.min(1.0, math.min(s.width / natural.width, s.height / natural.height));
		return Size(natural.width * factor, natural.height * factor);
	}
	double get _anchoFirma => _medidasFirma().width;
	double get _altoFirma => _medidasFirma().height;
	static const double _lado = ConfigSelloFirma.ladoImagen;
	Size get _medidaTexto => TextoDocumentoVisual.medir(_correlativoCtrl.text, _formatoTexto, _tamanos.isEmpty ? 500 : _tamanos.map((s) => s.width).reduce(math.min));
	double get _anchoCorrelativo => _medidaTexto.width;
	double get _altoCorrelativo => _medidaTexto.height;

	Offset? _posicionPorcentual;
	int _paginaFirma = 1;
	int _totalPaginas = 1;
	List<Size> _tamanos = const [];

	Uint8List _documentoUnido = Uint8List(0);
	List<DocumentoReferencial> _referenciales = [];

	String _motivoSeleccionado = '';
	String? _cargoSeleccionado;
	List<String> _motivosFirmaDisponibles = [];
	List<String> _motivosVbDisponibles = [];
	List<String> _cargosDisponibles = [];
	String _direccionOficina = '';
	List<String> _siglasVbDisponibles = [];
	String? _siglaVbSeleccionada;

	String? _urlAnexos;
	Offset? _posicionQr;
	bool _cargandoAnexos = false;

	@override
	void initState() {
		super.initState();
		_textoFocus.addListener(() {
			if (mounted && _textoFocus.hasFocus && !_textoExpandido) {
				setState(() => _textoExpandido = true);
			}
		});
		_cargarNotas();
		_cargarConfiguracionFirma();
		_pdfBase = widget.pdfBytes;
		_documentoUnido = _pdfBase;
		_wordGuardado = widget.wordOriginalBytes;
		if (_esWord) {
			_vigilarWord = Timer.periodic(const Duration(seconds: 2), (_) => _vigilarEstadoWord());
			_vigilarEstadoWord();
		}
		_nombreFirmante = widget.nombreFirmante;
		_dniFirmante = widget.dniFirmante;
		_hardwareDisponible = _nombreFirmante.isNotEmpty && _dniFirmante.isNotEmpty;
		_detector.onCambioHardware = (disponible) {
			_lecturaAutomatica = _alCambiarHardware(disponible);
		};
		_detector.iniciar();
		_verificarSiFirmado();
	}

	@override
	void dispose() {
		_vigilarWord?.cancel();
		_detector.detener();
		_notaCtrl.dispose();
		_paginaCtrl.dispose();
		_textoDocumentoFocus.dispose();
		_textoFocus.dispose();
		_correlativoCtrl.dispose();
		super.dispose();
	}

	Future<void>? _lecturaAutomatica;
	bool _buscandoManual = false;
	bool _finalizandoManual = false;
	bool _cancelarManual = false;

	Future<void> _alternarBusquedaManual() async {
		if (_buscandoManual) {
			setState(() {
				_cancelarManual = true;
				_finalizandoManual = true;
			});
			return;
		}
		if (_finalizandoManual || _procesando || !mounted) return;
		setState(() {
			_buscandoManual = true;
			_cancelarManual = false;
		});
		_detector.pausar();
		try {
			while (mounted && _detector.consultaPendiente) {
				await Future<void>.delayed(const Duration(milliseconds: 100));
			}
			await _lecturaAutomatica;
			while (mounted && !_cancelarManual) {
				try {
					final titular = await ApiService().obtenerTitular();
					if (!mounted || _cancelarManual) break;
					if (titular.nombre.trim().isEmpty || titular.nombre == 'Desconocido' || titular.dni == '00000000' || titular.dni.trim().isEmpty) {
						throw StateError('Datos del titular incompletos');
					}
					_detector.registrarLecturaManualCorrecta();
					setState(() {
						_hardwareDisponible = true;
						_nombreFirmante = titular.nombre;
						_dniFirmante = titular.dni;
					});
					break;
				} catch (e) {
					debugPrint('[DNIe manual] $e');
					if (!mounted || _cancelarManual) break;
					await Future<void>.delayed(const Duration(seconds: 1));
				}
			}
		} finally {
			if (mounted) {
				setState(() {
					_buscandoManual = false;
					_finalizandoManual = false;
				});
				_detector.reanudar();
			}
		}
	}

	Future<void> _alCambiarHardware(bool disponible) async {
		if (!mounted) return;
		if (disponible) {
			try {
				final titular = await ApiService().obtenerTitular();
				if (mounted) {
					setState(() {
						_hardwareDisponible = true;
						_nombreFirmante = titular.nombre;
						_dniFirmante = titular.dni;
					});
				}
			} catch (_) {
				if (mounted) setState(() => _hardwareDisponible = false);
			}
		} else {
			setState(() {
				_hardwareDisponible = false;
				_nombreFirmante = '';
				_dniFirmante = '';
			});
		}
	}

	Future<void> _verificarSiFirmado() async {
		if (!mounted) return;
		setState(() { _verificandoFirmas = true; _errorVerificacionFirmas = false; _documentoYaFirmado = true; });
		bool protegido = true;
		bool error = false;
		try {
			final resultado = await ApiService().verificar(pdfBytes: _pdfBase, nombreArchivo: widget.nombreArchivo).timeout(const Duration(seconds: 30));
			final firmas = resultado['firmas'];
			if (firmas is! List) throw StateError('Respuesta de verificación incompleta');
			protegido = firmas.isNotEmpty;
		} catch (_) { error = true; }
		if (!mounted) return;
		setState(() {
			_documentoYaFirmado = protegido;
			_verificandoFirmas = false;
			_errorVerificacionFirmas = error;
			_esModoVistoBueno = !protegido && !_hardwareDisponible;
			if (protegido) {
				_foliarDocumento = false;
				_reiniciarVb();
				_posicionCorrelativo = null;
			}
			final motivos = _esModoVistoBueno ? _motivosVbDisponibles : _motivosFirmaDisponibles;
			final activo = JsonStorage.getString(_esModoVistoBueno ? 'vb_motivo_activo' : 'firma_motivo_activo');
			_motivoSeleccionado = activo != null && motivos.contains(activo) ? activo : (motivos.isEmpty ? (_esModoVistoBueno ? 'Visto bueno' : '') : motivos.first);
		});
	}

	void _cargarConfiguracionFirma() {
		final motivosFirmaExtra = (JsonStorage.getJson('firma_motivos_extra') as List?)?.cast<String>() ?? [];
		_motivosFirmaDisponibles = [...motivosFirmaPred, ...motivosFirmaExtra];
		_cargosDisponibles = (JsonStorage.getJson('firma_cargos') as List?)?.cast<String>() ?? [];
		final motivosVbExtra = (JsonStorage.getJson('vb_motivos_extra') as List?)?.cast<String>() ?? [];
		_motivosVbDisponibles = [...motivosVistoBuenoPred, ...motivosVbExtra];

		final firmaActiva = JsonStorage.getString('firma_motivo_activo');
		_motivoSeleccionado = (firmaActiva != null && _motivosFirmaDisponibles.contains(firmaActiva)) ? firmaActiva : (_motivosFirmaDisponibles.isNotEmpty ? _motivosFirmaDisponibles.first : '');

		final cargoActivo = JsonStorage.getString('firma_cargo_activo');
		_cargoSeleccionado = (cargoActivo != null && _cargosDisponibles.contains(cargoActivo)) ? cargoActivo : (_cargosDisponibles.isNotEmpty ? _cargosDisponibles.first : null);

		_direccionOficina = JsonStorage.getString('firma_direccion_oficina') ?? '';
		_siglasVbDisponibles = (JsonStorage.getJson('vb_siglas') as List?)?.whereType<String>().where((s) => s.isNotEmpty).toSet().toList() ?? [];
		final siglaGuardada = JsonStorage.getString('vb_siglas_activo');
		_siglaVbSeleccionada = _siglasVbDisponibles.contains(siglaGuardada) ? siglaGuardada : (_siglasVbDisponibles.isNotEmpty ? _siglasVbDisponibles.first : null);

		_esModoVistoBueno = false;
		_foliarDocumento = true;
	}

	void _alternarModo(bool irAVistoBueno) {
		if (_procesando || _cargandoAnexos || _preparandoEnlace || _reinicioPendiente) return;
		if (_esModoVistoBueno == irAVistoBueno || _verificandoFirmas || (_documentoYaFirmado && irAVistoBueno)) return;

		final sesion = _sesionAnexos;
		String? nuevoDestino;
		if (sesion != null) {
			try {
				final rutaBase = obtenerRutaNextcloud();
				nuevoDestino = irAVistoBueno ? '$rutaBase$proyectados' : '$rutaBase$firmados';
			} catch (e) {
				ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error al actualizar la ruta de destino: $e')));
				return;
			}
		}

		setState(() {
			_esModoVistoBueno = irAVistoBueno;
			_vbTodas = false;
			_reiniciarVb();
			_posicionPorcentual = null;
			if (_esModoVistoBueno) {
				if (!_motivosVbDisponibles.contains(_motivoSeleccionado)) {
					_motivoSeleccionado = _motivosVbDisponibles.isNotEmpty ? _motivosVbDisponibles.first : 'Visto bueno';
				}
			} else {
				if (!_motivosFirmaDisponibles.contains(_motivoSeleccionado)) {
					_motivoSeleccionado = _motivosFirmaDisponibles.isNotEmpty ? _motivosFirmaDisponibles.first : '';
				}
			}
			if (sesion != null && nuevoDestino != null) sesion.destino = nuevoDestino;
		});
	}

	Future<void> _actualizarDocumentoUnido() async {
		if (_referenciales.isEmpty) {
			setState(() => _documentoUnido = _pdfBase);
			return;
		}

		setState(() => _procesando = true);
		try {
			final documentoFinal = sf.PdfDocument();
			final List<Uint8List> todosLosPdfs = [_pdfBase, ..._referenciales.map((r) => r.bytes)];
			sf.PdfSection? seccion;

			for (final bytesPdf in todosLosPdfs) {
				final documentoFuente = sf.PdfDocument(inputBytes: bytesPdf);
				for (int i = 0; i < documentoFuente.pages.count; i++) {
					final paginaFuente = documentoFuente.pages[i];
					final template = paginaFuente.createTemplate();
					if (seccion == null || seccion.pageSettings.size != template.size) {
						seccion = documentoFinal.sections!.add();
						seccion.pageSettings.size = template.size;
						seccion.pageSettings.margins.all = 0;
					}
					seccion.pages.add().graphics.drawPdfTemplate(template, const Offset(0, 0));
				}
				documentoFuente.dispose();
			}

			final List<int> resultado = await documentoFinal.save();
			documentoFinal.dispose();

			setState(() {
				_documentoUnido = Uint8List.fromList(resultado);
				_procesando = false;
			});
		} catch (e) {
			debugPrint('Error al unir: $e');
			setState(() => _procesando = false);
		}
	}

	// Future<void> _agregarReferencial() async {
	// 	setState(() => _procesando = true);
	// 	bool yaFirmado = false;
	// 	try {
	// 		yaFirmado = await ApiService().estaFirmado(pdfBytes: widget.pdfBytes, nombreArchivo: widget.nombreArchivo);
	// 	} catch (e) {
	// 		debugPrint('Error verificando firma: $e');
	// 	} finally {
	// 		setState(() => _procesando = false);
	// 	}

	// 	if (yaFirmado && mounted) {
	// 		final anchoModal = MediaQuery.of(context).size.width * 0.6;
	// 		final confirmar = await showDialog<bool>(
	// 			context: context,
	// 			barrierDismissible: false,
	// 			builder: (ctx) => AlertDialog(
	// 				shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ctx.radiusLg)),
	// 				insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
	// 				content: SizedBox(
	// 					width: anchoModal,
	// 					child: Column(
	// 						mainAxisSize: MainAxisSize.min,
	// 						children: [
	// 							Icon(Icons.warning_amber_rounded, color: ctx.errorRed, size: 48),
	// 							const SizedBox(height: 16),
	// 							Text('Documento ya firmado', style: TextStyle(fontWeight: FontWeight.bold, color: ctx.errorRed, fontSize: 20), textAlign: TextAlign.center),
	// 							const SizedBox(height: 12),
	// 							Text('El documento actual ya contiene firmas digitales.', style: TextStyle(fontWeight: FontWeight.bold, color: ctx.textDark, fontSize: 14), textAlign: TextAlign.center),
	// 							const SizedBox(height: 12),
	// 							Text('Si añades un documento referencial, el sistema reconstruirá el PDF y **perderás todas las firmas existentes**. Esta acción no se puede deshacer.', style: TextStyle(color: ctx.textGrey, fontSize: 13), textAlign: TextAlign.center),
	// 						],
	// 					),
	// 				),
	// 				actionsPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
	// 				actions: [
	// 					Row(
	// 						mainAxisAlignment: MainAxisAlignment.end,
	// 						children: [
	// 							TextButton(onPressed: () => Navigator.pop(ctx, false), style: TextButton.styleFrom(foregroundColor: ctx.textGrey), child: const Text('Cancelar')),
	// 							const SizedBox(width: 12),
	// 							ElevatedButton(onPressed: () => Navigator.pop(ctx, true), style: ElevatedButton.styleFrom(backgroundColor: ctx.errorRed), child: const Text('Añadir y perder firmas')),
	// 						],
	// 					),
	// 				],
	// 			),
	// 		);
	// 		if (confirmar != true) return;
	// 	}

	// 	final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf'], withData: true);
	// 	if (result != null && result.files.single.bytes != null) {
	// 		setState(() {
	// 			_panelLateral = _PanelLateral.referenciales;
	// 			_referenciales.add(DocumentoReferencial(id: DateTime.now().millisecondsSinceEpoch.toString(), nombre: result.files.single.name, bytes: result.files.single.bytes!));
	// 			_actualizarDocumentoUnido();
	// 		});
	// 	}
	// }





	void _eliminarReferencial(String id) {
		setState(() {
			_referenciales.removeWhere((element) => element.id == id);
			_actualizarDocumentoUnido();
		});
	}

	Future<void> _abrirAnexos() async {
		if (_procesando || _documentoYaFirmado || _cargandoAnexos) return;
		setState(() => _panelLateral = _PanelLateral.anexos);
		if (_reinicioPendiente || _urlAnexos != null) return;
		await _prepararAnexosEnParalelo(abrirSelector: _sesionAnexos == null && _anexosPendientes.isEmpty);
	}

	Future<void> _agregarAnexos() async {
		if (_procesando || _documentoYaFirmado || _cargandoAnexos || _reinicioPendiente) return;
		await _prepararAnexosEnParalelo(abrirSelector: true);
	}

	Future<void> _prepararAnexosEnParalelo({required bool abrirSelector}) async {
		setState(() {
			_cargandoAnexos = true;
			_panelLateral = _PanelLateral.anexos;
		});
		try {
			await Future.wait<void>([
				if (abrirSelector) _seleccionarArchivosAnexos(),
				if (_urlAnexos == null) _prepararEnlaceAnexos(),
			]);
		} finally {
			if (mounted) setState(() => _cargandoAnexos = false);
		}
	}

	Future<void> _prepararEnlaceAnexos() async {
		_preparandoEnlace = true;
		try {
			final rutaBase = obtenerRutaNextcloud();
			final carpetaDestino = _esModoVistoBueno ? '$rutaBase$proyectados' : '$rutaBase$firmados';
			_sesionAnexos ??= await AnexosService.reservarSesion(carpetaDestino, widget.nombreArchivo);
			await AnexosService.prepararSesion(_sesionAnexos!);
			final url = _sesionAnexos!.url;
			if (!mounted) return;
			if (url == null) throw StateError('No se pudo generar el enlace público de anexos.');
			setState(() {
				_urlAnexos = url;
				_posicionQr ??= _limitarQr(const Offset(0.1, 0.9), _paginaFirma);
			});
		} catch (e) {
			if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error al crear enlace: $e')));
		} finally {
			_preparandoEnlace = false;
		}
	}

	Future<void> _seleccionarArchivosAnexos() async {
		try {
			final result = await FilePicker.platform.pickFiles(allowMultiple: true, type: FileType.custom, allowedExtensions: ['pdf', 'docx', 'doc']);
			if (result == null) return;
			final archivos = result.paths.whereType<String>().map((ruta) => File(ruta)).toList();
			if (archivos.isEmpty) return;
			for (final archivo in archivos) {
				if (!['.pdf', '.docx', '.doc'].contains(p.extension(archivo.path).toLowerCase())) throw StateError('Solo se admiten archivos PDF y Word.');
				if (!await archivo.exists()) throw StateError('Archivo no encontrado: ${archivo.path}');
			}
			if (!mounted) return;
			setState(() {
				for (final archivo in archivos) {
					if (!_anexosPendientes.any((existente) => existente.path == archivo.path)) {
						_anexosPendientes.add(archivo);
					}
				}
			});

		} catch (e) {
			debugPrint('[Anexos] Error: $e');
			if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error al añadir anexos: $e')));
		}
	}

	Future<void> _reiniciarAnexos() async {
		if (_procesando || _cargandoAnexos || _preparandoEnlace) return;
		setState(() { _cargandoAnexos = true; _reinicioPendiente = true; });
		try {
			if (_sesionAnexos != null) await AnexosService.reiniciarSesion(_sesionAnexos!);
			if (!mounted) return;
			setState(() {
				_sesionAnexos = null;
				_anexosPendientes.clear();
				_anexoSeleccionado = null;
				_urlAnexos = null;
				_posicionQr = null;
				_reinicioPendiente = false;
				_panelLateral = _PanelLateral.ninguno;
			});
		} catch (e) {
			if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se completó el reinicio. Reintenta: $e')));
		} finally {
			if (mounted) setState(() => _cargandoAnexos = false);
		}
	}

	void _eliminarAnexo(String ruta) {
		if (_cargandoAnexos || _reinicioPendiente) return;
		setState(() {
			_anexosPendientes.removeWhere((archivo) => archivo.path == ruta);
			if (_anexoSeleccionado?.path == ruta) _anexoSeleccionado = null;
		});
	}

	Offset _limitar(Offset p, int pagina) {
		if (_tamanos.isEmpty) return p;
		final s = _tamanos[pagina - 1];
		final double anchoActual = _esModoVistoBueno ? 56.0 : _medidasFirma(pagina).width;
		final double altoActual = _esModoVistoBueno ? 56.0 : _medidasFirma(pagina).height;
		final double maxX = (1 - (anchoActual / s.width)) + (_esModoVistoBueno ? 10 / s.width : 0);
		final double maxY = (1 - (altoActual / s.height)) + (_esModoVistoBueno ? 10 / s.height : 0);
		return Offset(p.dx.clamp(0.0, maxX.clamp(0.0, 1.0)), p.dy.clamp(0.0, maxY.clamp(0.0, 1.0)));
	}

	Offset _limitarCorrelativo(Offset p, int pagina) {
		if (_tamanos.isEmpty) return p;
		final s = _tamanos[pagina - 1];
		final maxX = (1 - (_anchoCorrelativo / s.width)).clamp(0.0, 1.0);
		final maxY = (1 - (_altoCorrelativo / s.height)).clamp(0.0, 1.0);
		return Offset(p.dx.clamp(0.0, maxX), p.dy.clamp(0.0, maxY));
	}

	Offset _limitarQr(Offset p, int pagina) {
		if (_tamanos.isEmpty) return p;
		final s = _tamanos[pagina - 1];
		final maxX = (1 - (QrVisual.ancho / s.width)).clamp(0.0, 1.0);
		final maxY = (1 - (QrVisual.alto / s.height)).clamp(0.0, 1.0);
		return Offset(p.dx.clamp(0.0, maxX), p.dy.clamp(0.0, maxY));
	}

	void _irAPagina(int pagina) {
		if (!_pdfController.isReady) return;
		_pdfController.goToPage(pageNumber: pagina, anchor: PdfPageAnchor.all);
	}

	void _cambiarPagina(int delta) {
		final nueva = (_paginaFirma + delta).clamp(1, _totalPaginas);
		if (nueva == _paginaFirma) return;
		setState(() {
			_paginaFirma = nueva;
			_paginaCtrl.text = nueva.toString();
			if (_posicionPorcentual != null) _posicionPorcentual = _limitar(_posicionPorcentual!, nueva);

			if (_posicionQr != null) _posicionQr = _limitarQr(_posicionQr!, nueva);
		});
		_irAPagina(nueva);
	}

	void _irAPaginaInput(String valor) {
		final num = int.tryParse(valor);
		if (num != null && num >= 1 && num <= _totalPaginas) {
			if (num == _paginaFirma) return;
			setState(() {
				_paginaFirma = num;
				if (_posicionPorcentual != null) _posicionPorcentual = _limitar(_posicionPorcentual!, num);

				if (_posicionQr != null) _posicionQr = _limitarQr(_posicionQr!, num);
			});
			_irAPagina(num);
		} else {
			_paginaCtrl.text = _paginaFirma.toString();
		}
	}

	void _alSoltar(DragTargetDetails<Uint8List> details) {
		if (_verificandoFirmas || _errorVerificacionFirmas || _procesando || (_documentoYaFirmado && _esModoVistoBueno)) return;
		if (!_pdfController.isReady || _tamanos.isEmpty) return;
		final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
		if (box == null) return;
		final centroGlobal = details.offset + (_esModoVistoBueno ? const Offset(_ladoVb / 2, _ladoVb / 2) : Offset(_anchoFirma / 2, _altoFirma / 2));
		final local = box.globalToLocal(centroGlobal);
		final inversa = Matrix4.inverted(_pdfController.value);
		final doc = MatrixUtils.transformPoint(inversa, local);
		final layouts = _pdfController.layout.pageLayouts;
		int idx = 0;
		double mejor = double.infinity;
		for (int i = 0; i < layouts.length; i++) {
			final r = layouts[i];
			final dx = math.max(math.max(r.left - doc.dx, 0.0), doc.dx - r.right);
			final dy = math.max(math.max(r.top - doc.dy, 0.0), doc.dy - r.bottom);
			final d = dx * dx + dy * dy;
			if (d < mejor) { mejor = d; idx = i; }
		}
		final rect = layouts[idx];
		final size = _tamanos[idx];
		final cx = (doc.dx - rect.left) / rect.width;
		final cy = (doc.dy - rect.top) / rect.height;
		setState(() {
			_paginaFirma = idx + 1;
			_paginaCtrl.text = (idx + 1).toString();
			if (_esModoVistoBueno) {
				final pos = _limitarVb(Offset(cx - _ladoVb / size.width / 2, cy - _ladoVb / size.height / 2), idx + 1);
				if (_vbTodas) {
					_vbReferencia = pos;
				} else {
					_vbPosiciones.putIfAbsent(idx + 1, () => []).add(pos);
				}
			} else {
				_posicionPorcentual = _limitar(Offset(cx - (_anchoFirma / size.width) / 2, cy - (_altoFirma / size.height) / 2), idx + 1);
			}
		});
	}

	void _alSoltarCorrelativo(DragTargetDetails<_ArrastreCorrelativo> details) {
		if (_documentoYaFirmado || _verificandoFirmas || _procesando || _bloqueoWord) return;
		if (!_pdfController.isReady || _tamanos.isEmpty) return;
		final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
		if (box == null) return;
		final centroGlobal = details.offset + Offset(_anchoCorrelativo / 2, _altoCorrelativo / 2);
		final local = box.globalToLocal(centroGlobal);
		final inversa = Matrix4.inverted(_pdfController.value);
		final doc = MatrixUtils.transformPoint(inversa, local);
		final layouts = _pdfController.layout.pageLayouts;
		int idx = 0;
		double mejor = double.infinity;
		for (int i = 0; i < layouts.length; i++) {
			final r = layouts[i];
			final dx = math.max(math.max(r.left - doc.dx, 0.0), doc.dx - r.right);
			final dy = math.max(math.max(r.top - doc.dy, 0.0), doc.dy - r.bottom);
			final d = dx * dx + dy * dy;
			if (d < mejor) { mejor = d; idx = i; }
		}
		final rect = layouts[idx];
		final size = _tamanos[idx];
		final cx = (doc.dx - rect.left) / rect.width;
		final cy = (doc.dy - rect.top) / rect.height;
		setState(() {
			_paginaTexto = idx + 1;
			_posicionCorrelativo = _limitarCorrelativo(Offset(cx - (_anchoCorrelativo / size.width) / 2, cy - (_altoCorrelativo / size.height) / 2), idx + 1);
		});
		_textoDocumentoFocus.requestFocus();
	}

	void _alSoltarQr(DragTargetDetails<_ArrastreQr> details) {
		if (_documentoYaFirmado || _procesando) return;
		if (!_pdfController.isReady || _tamanos.isEmpty) return;
		final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
		if (box == null) return;
		final centroGlobal = details.offset + const Offset(QrVisual.ancho / 2, QrVisual.alto / 2);
		final local = box.globalToLocal(centroGlobal);
		final inversa = Matrix4.inverted(_pdfController.value);
		final doc = MatrixUtils.transformPoint(inversa, local);
		final layouts = _pdfController.layout.pageLayouts;
		int idx = 0;
		double mejor = double.infinity;
		for (int i = 0; i < layouts.length; i++) {
			final r = layouts[i];
			final dx = math.max(math.max(r.left - doc.dx, 0.0), doc.dx - r.right);
			final dy = math.max(math.max(r.top - doc.dy, 0.0), doc.dy - r.bottom);
			final d = dx * dx + dy * dy;
			if (d < mejor) { mejor = d; idx = i; }
		}
		final rect = layouts[idx];
		final size = _tamanos[idx];
		final cx = (doc.dx - rect.left) / rect.width;
		final cy = (doc.dy - rect.top) / rect.height;
		setState(() {
			_paginaFirma = idx + 1;
			_paginaCtrl.text = (idx + 1).toString();
			_posicionQr = _limitarQr(Offset(cx - (QrVisual.ancho / size.width) / 2, cy - (QrVisual.alto / size.height) / 2), idx + 1);
		});
	}

	Future<void> _entregarConfirmacion(Map<String, dynamic> datos) async {
		datos['recortado'] = _recortado;
		datos['hashNotasOrigen'] = _hashNotas ?? NotasService.hashBytes(_recortado ? _pdfBase : (widget.wordOriginalBytes ?? widget.pdfBytes));
		final confirmar = widget.alConfirmar;
		if (confirmar == null) {
			Navigator.of(context).pop(datos);
			return;
		}
		final exito = await confirmar(context, datos);
		if (mounted && exito) Navigator.of(context).pop(datos);
	}

	Future<void> _confirmar() async {
		if (_procesando || _guardandoNota || _bloqueoWord || _actualizandoWord || _wordDesactualizado || _tamanos.isEmpty) return;
		if (_esWord && await WordEdicionService.estado(widget.rutaArchivoOriginal!) != 'cerrado') {
			if (mounted) setState(() => _estadoWord = 'incierto');
			return;
		}
		if (!mounted || _procesando || _bloqueoWord) return;
		if (_anexoSeleccionado != null) return;
		if (_cargandoAnexos || _reinicioPendiente) return;
		if (_verificandoFirmas || _errorVerificacionFirmas || (!_haySello && !_hayTexto) || (_documentoYaFirmado && _esModoVistoBueno)) return;
		if ((_sesionAnexos != null || _anexosPendientes.isNotEmpty) && _urlAnexos == null) {
			ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo preparar el enlace de anexos. Vuelve a presionar el botón de nube.')));
			return;
		}
		if (!_soloTexto && (_buscandoManual || (!_esModoVistoBueno && !_hardwareDisponible))) return;
		if (_urlAnexos != null && _posicionQr == null) {
			ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Debes arrastrar el QR de anexos al documento antes de firmar.')));
			return;
		}

		setState(() => _procesando = true);
		_detector.pausar();

		try {
			if (_esWord && !listEquals(_wordGuardado, await File(widget.rutaArchivoOriginal!).readAsBytes())) {
				throw StateError('El Word cambio. Espera la actualizacion de la vista previa.');
			}
			final yaFirmado = _documentoYaFirmado;
			if (!yaFirmado) {
				final resultado = await ApiService().verificar(pdfBytes: _pdfBase, nombreArchivo: widget.nombreArchivo).timeout(const Duration(seconds: 30));
				final firmas = resultado['firmas'];
				if (firmas is! List || firmas.isNotEmpty) {
					await _verificarSiFirmado();
					throw StateError('El documento no admite modificaciones.');
				}
			}
			if (!mounted) return;
			if (_soloTexto) {
				if (_anexosPendientes.isNotEmpty || _sesionAnexos != null || _posicionQr != null) throw StateError('Retira los anexos o coloca una firma o visto bueno antes de confirmar.');
				final bytes = await TextoDocumentoVisual.incorporar(_documentoUnido, _paginaTexto, _posicionCorrelativo!, _correlativoCtrl.text, _formatoTexto, _medidaTexto);
				if (!mounted) return;
				final guardado = await guardarModificacion(context, bytes, widget.nombreArchivo);
				if (mounted && guardado) Navigator.of(context).pop(null);
				return;
			}

			final boundary = _selloKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
			if (boundary == null) throw Exception('No se encontró el sello visual');
			await Future.delayed(const Duration(milliseconds: 100));
			final image = await boundary.toImage(pixelRatio: 3.0);
			final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
			final pngBytes = byteData!.buffer.asUint8List();

			if (_esWord && _esModoVistoBueno && !_convertirVbAPdf && !_hayTexto) {
				if (_referenciales.isNotEmpty) throw StateError('No se pueden unir PDF al DOCX. Usa documentos referenciales por enlace.');
				final objetos = <Map<String, dynamic>>[];
				void agregar(String tipo, int pagina, double x, double y, double ancho, double alto, Map<String, dynamic> datos) {
					objetos.add({'tipo': tipo, 'pagina': pagina, 'x': x, 'y': y, 'ancho': ancho, 'alto': alto, ...datos});
				}
				for (int n = 1; n <= _totalPaginas; n++) {
					final size = _tamanos[n - 1];
					if (_foliarDocumento) agregar('folio', n, size.width - 30, size.height - 20, 25, 16, {'texto': '${_totalPaginas - n + 1}', 'fuente': 8});
					for (final pos in _vistosEnPagina(n)) {
						agregar('rubrica', n, pos.dx * size.width, pos.dy * size.height, _ladoVb, _ladoVb, {'imagen': pngBytes});
					}
				}
				final size = _tamanos[_paginaFirma - 1];

				if (_posicionQr != null && _urlAnexos != null) {
					final pos = _posicionQr!;
					final x = pos.dx * size.width;
					final y = pos.dy * size.height;
					final boundaryQr = _qrKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
					if (boundaryQr == null) throw StateError('No se pudo capturar el QR.');
					final qr = await boundaryQr.toImage(pixelRatio: 6);
					final datos = await qr.toByteData(format: ui.ImageByteFormat.png);
					qr.dispose();
					agregar('qr', _paginaFirma, x + QrVisual.margen, y + QrVisual.alto - QrVisual.margen - QrVisual.ladoQr, QrVisual.ladoQr, QrVisual.ladoQr, {'imagen': datos!.buffer.asUint8List(), 'url': _urlAnexos});
					final fuente = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, QrVisual.fuenteUrl, style: sf.PdfFontStyle.bold);
					final tam = math.min(QrVisual.fuenteUrl, QrVisual.fuenteUrl * QrVisual.anchoUrl / fuente.measureString(_urlAnexos!).width);
					final top = y + QrVisual.alto - QrVisual.margen - QrVisual.margenInferiorUrl - tam * 2.5;
					agregar('titulo', _paginaFirma, x + QrVisual.xUrl, top, QrVisual.anchoUrl, tam * 1.5, {'texto': QrVisual.titulo, 'fuente': tam});
					agregar('url', _paginaFirma, x + QrVisual.xUrl, top + tam * 1.3, QrVisual.anchoUrl, tam * 1.5, {'texto': _urlAnexos, 'fuente': tam, 'negrita': true, 'url': _urlAnexos});
				}
				final word = await WordEdicionService.incorporar(_wordGuardado!, objetos, paginas: _totalPaginas);
				if (!mounted) return;
				await _entregarConfirmacion({'pdfBytes': _pdfBase, 'docxBytes': word, 'requiereFirma': false, 'anexosPendientes': List<File>.from(_anexosPendientes), 'sesionAnexos': _sesionAnexos, 'urlAnexos': _urlAnexos});
				return;
			}
			Uint8List documentoParaFirmar = _documentoUnido;
			if (!_documentoYaFirmado && _esWord && _foliarDocumento && _referenciales.isEmpty && !_hayTexto) {
				final folios = <Map<String, dynamic>>[];
				for (int n = 1; n <= _totalPaginas; n++) {
					final size = _tamanos[n - 1];
					folios.add({'tipo': 'folio', 'pagina': n, 'x': size.width - 30, 'y': size.height - 20, 'ancho': 25, 'alto': 16, 'texto': '${_totalPaginas - n + 1}', 'fuente': 8});
				}
				final word = await WordEdicionService.incorporar(_wordGuardado!, folios, paginas: _totalPaginas);
				documentoParaFirmar = await ConversorService.instancia.convertirWordAPdf(docxBytes: word, nombreArchivo: 'documento.docx');
				final prueba = sf.PdfDocument(inputBytes: documentoParaFirmar);
				final coincide = prueba.pages.count == _totalPaginas;
				prueba.dispose();
				if (!coincide) throw StateError('La paginacion definitiva no coincide con la vista previa.');
			}

			if (!_documentoYaFirmado) {
				if ((_foliarDocumento && !yaFirmado) || _posicionCorrelativo != null || _posicionQr != null) {
					final docFoliar = sf.PdfDocument(inputBytes: documentoParaFirmar);
					try {
					final int total = docFoliar.pages.count;

					if (_foliarDocumento && !yaFirmado && (!_esWord || _referenciales.isNotEmpty || _hayTexto)) {
						final fuenteFoliar = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 8);
						final negroFoliar = sf.PdfSolidBrush(sf.PdfColor(0, 0, 0));
						for (int i = 0; i < total; i++) {
							final page = docFoliar.pages[i];
							final numFolio = total - i;
							final xFolio = page.size.width - 30;
							final yFolio = page.size.height - 20;
							page.graphics.drawString('$numFolio', fuenteFoliar, brush: negroFoliar, bounds: Rect.fromLTWH(xFolio, yFolio, 0, 0));
						}
					}

					if (_hayTexto) {
						await TextoDocumentoVisual.dibujar(docFoliar.pages[_paginaTexto - 1], _posicionCorrelativo!, _correlativoCtrl.text, _formatoTexto, _medidaTexto);
					}

					if (_posicionQr != null && _urlAnexos != null) {
						final page = docFoliar.pages[_paginaFirma - 1];
						final pos = _posicionQr!;
						final xBox = pos.dx * page.size.width;
						final yBox = pos.dy * page.size.height;
						
						final boundaryQr = _qrKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
						if (boundaryQr == null) throw StateError('No se pudo capturar el QR.');
						final qrImageCaptured = await boundaryQr.toImage(pixelRatio: 6.0);
						final datosQr = await qrImageCaptured.toByteData(format: ui.ImageByteFormat.png);
						qrImageCaptured.dispose();
						if (datosQr == null) throw StateError('No se pudo generar la imagen del QR.');
						final url = _urlAnexos!;
						final rectQr = Rect.fromLTWH(xBox + QrVisual.margen, yBox + QrVisual.alto - QrVisual.margen - QrVisual.ladoQr, QrVisual.ladoQr, QrVisual.ladoQr);
						page.graphics.drawImage(sf.PdfBitmap(datosQr.buffer.asUint8List()), rectQr);
						var fuente = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, QrVisual.fuenteUrl, style: sf.PdfFontStyle.bold);
						final anchoTexto = fuente.measureString(url).width;
						if (anchoTexto > QrVisual.anchoUrl) {
							fuente = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, QrVisual.fuenteUrl * QrVisual.anchoUrl / anchoTexto, style: sf.PdfFontStyle.bold);
						}
						final medida = fuente.measureString(url);
						final rectUrl = Rect.fromLTWH(xBox + QrVisual.xUrl, yBox + QrVisual.alto - QrVisual.margen - QrVisual.margenInferiorUrl - medida.height, medida.width, medida.height);
						final fuenteTitulo = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, fuente.size);
						page.graphics.drawString(QrVisual.titulo, fuenteTitulo, brush: sf.PdfSolidBrush(sf.PdfColor(0, 0, 0)), bounds: Rect.fromLTWH(xBox + QrVisual.xUrl, rectUrl.top - fuenteTitulo.measureString(QrVisual.titulo).height, QrVisual.anchoUrl, fuenteTitulo.measureString(QrVisual.titulo).height));
						page.graphics.drawString(url, fuente, brush: sf.PdfSolidBrush(sf.PdfColor(0, 0, 0)), bounds: rectUrl);
						page.annotations.add(sf.PdfUriAnnotation(bounds: rectUrl, uri: url));
						page.annotations.add(sf.PdfUriAnnotation(bounds: rectQr, uri: url));
					}

					final foliadoBytes = await docFoliar.save();
					documentoParaFirmar = Uint8List.fromList(foliadoBytes);
					} finally { docFoliar.dispose(); }
				}
			}

			if (_esModoVistoBueno) {
				final decoded = img.decodeImage(pngBytes);
				if (decoded == null) throw Exception('No se pudo decodificar la imagen');
				final bitmap = sf.PdfBitmap(img.encodePng(decoded));
				final document = sf.PdfDocument(inputBytes: documentoParaFirmar);
				for (int numero = 1; numero <= document.pages.count; numero++) {
					final page = document.pages[numero - 1];
					for (final pos in _vistosEnPagina(numero)) {
						page.graphics.drawImage(bitmap, Rect.fromLTWH(pos.dx * page.size.width, pos.dy * page.size.height, _ladoVb, _ladoVb));
					}
				}
				final List<int> resultado = await document.save();
				document.dispose();
				if (!mounted) return;
				await _entregarConfirmacion({'pdfBytes': Uint8List.fromList(resultado), 'requiereFirma': false, 'anexosPendientes': List<File>.from(_anexosPendientes), 'sesionAnexos': _sesionAnexos, 'urlAnexos': _urlAnexos});
			} else {
				final pos = _posicionPorcentual!;
				final pageSize = _tamanos[_paginaFirma - 1];
				double xPuntos = pos.dx * pageSize.width;
				double yPuntos = pos.dy * pageSize.height;
				xPuntos = xPuntos.clamp(0.0, math.max(0.0, pageSize.width - _anchoFirma));
				yPuntos = yPuntos.clamp(0.0, math.max(0.0, pageSize.height - _altoFirma));
				if (!mounted) return;
				await _entregarConfirmacion({
					'pdfBytes': documentoParaFirmar,
					'requiereFirma': true,
					'anexosPendientes': List<File>.from(_anexosPendientes),
					'sesionAnexos': _sesionAnexos, 'urlAnexos': _urlAnexos,
					'imagenSello': pngBytes,
					'pagina': _paginaFirma,
					'x': xPuntos,
					'y': yPuntos,
					'ancho': _anchoFirma,
					'alto': _altoFirma,
				});
			}
		} catch (e) {
			debugPrint('[EditorFirma] Error: $e');
			if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
		} finally {
			if (mounted) {
				setState(() => _procesando = false);
				_detector.reanudar();
			}
		}
	}

	@override
	Widget build(BuildContext context) {
		final widgetFantasma = Positioned(
			left: -2000,
			child: Material(
				color: Colors.transparent,
				child: RepaintBoundary(
					key: _selloKey,
					child: SizedBox(
						width: _esModoVistoBueno ? _ladoVb : _anchoFirma,
						height: _esModoVistoBueno ? _ladoVb : _altoFirma,
						child: _esModoVistoBueno ? _selloVb() : SelloFirmaVisual(
							esModoVistoBueno: _esModoVistoBueno,
							hardwareDisponible: _hardwareDisponible,
							nombreFirmante: _nombreFirmante,
							dniFirmante: _dniFirmante,
							cargoSeleccionado: _cargoSeleccionado ?? '',
							motivoSeleccionado: _motivoSeleccionado,
							direccionOficina: _direccionOficina,
							totalPaginas: _totalPaginas,
							imagenFirmaBytes: widget.imagenFirmaBytes,
							imagenVistoBuenoBytes: widget.imagenVistoBuenoBytes,
							anchoFirma: _anchoFirma,
							altoFirma: _altoFirma,
							ladoImagen: _lado,
						),
					),
				),
			),
		);

		final qrFantasma = _urlAnexos != null ? Positioned(
			left: -2000,
			child: Material(
				color: Colors.transparent,
				child: RepaintBoundary(
					key: _qrKey,
					child: QrVisual.imagenQr(_urlAnexos!),
				),
			),
		) : const SizedBox.shrink();

		return PopScope(
			canPop: !_procesando && !_cargandoAnexos,
			child: Scaffold(
			backgroundColor: context.backgroundLight,
			appBar: AppBar(title: Tooltip(message: widget.nombreArchivo, child: Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: Text(p.basenameWithoutExtension(widget.nombreArchivo), maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis)), Text(_recortado ? '.pdf' : p.extension(widget.nombreArchivo))])), elevation: 0, backgroundColor: context.surfaceWhite, foregroundColor: context.textDark),
			body: Row(
				children: [
					if (_panelLateral == _PanelLateral.referenciales && _referenciales.isNotEmpty)
						DocumentosSidebar(
							nombreArchivo: widget.nombreArchivo,
							referenciales: _referenciales,
							onCerrar: () => setState(() => _panelLateral = _PanelLateral.ninguno),
							onEliminar: _eliminarReferencial,
							onReorder: (oldIndex, newIndex) {
								setState(() {
									if (newIndex > oldIndex) newIndex -= 1;
									final item = _referenciales.removeAt(oldIndex);
									_referenciales.insert(newIndex, item);
									_actualizarDocumentoUnido();
								});
							},
						),
					if (_panelLateral == _PanelLateral.anexos)
						AnexosSlider(
							nombreArchivo: widget.nombreArchivo,
							anexos: _anexosPendientes,
							rutaSeleccionada: _anexoSeleccionado?.path,
							onSeleccionar: (archivo) => setState(() => _anexoSeleccionado = archivo),
							onEliminar: _eliminarAnexo,
							onReiniciar: _reiniciarAnexos,
							puedeReiniciar: _sesionAnexos != null || _reinicioPendiente || _anexosPendientes.isNotEmpty,
							onAgregar: _agregarAnexos,
							onCerrar: () => setState(() {
								_panelLateral = _PanelLateral.ninguno;
								_anexoSeleccionado = null;
							}),
							ocupado: _cargandoAnexos || _procesando || _preparandoEnlace,
						),
					Expanded(
						child: IndexedStack(
							index: _anexoSeleccionado == null ? 0 : 1,
							sizing: StackFit.expand,
							children: [
								Container(
									margin: const EdgeInsets.all(24),
									decoration: BoxDecoration(color: context.surfaceGrey, borderRadius: BorderRadius.circular(context.radiusLg), border: Border.all(color: context.borderColor)),
									child: ClipRRect(
										borderRadius: BorderRadius.circular(context.radiusLg),
										child: Stack(
											key: _stackKey,
											children: [
												if (_documentoUnido.isNotEmpty)
													PdfViewer.data(
														key: ValueKey((_revisionVista, _documentoUnido.length)),
														_documentoUnido,
														sourceName: widget.nombreArchivo,
														controller: _pdfController,
														params: PdfViewerParams(
															backgroundColor: context.surfaceGrey,
															pageDropShadow: BoxShadow(color: (_esWord ? const Color(0xFF185ABD) : const Color(0xFFD32F2F)).withOpacity(0.35), blurRadius: 8, spreadRadius: 1, offset: const Offset(0, 2)),
															onViewerReady: (document, controller) {
																setState(() {
																	_totalPaginas = document.pages.length;
																	_tamanos = document.pages.map((p) => Size(p.width, p.height)).toList();
																	if (_posicionPorcentual != null) _posicionPorcentual = _limitar(_posicionPorcentual!, _paginaFirma);
																	if (_posicionCorrelativo != null) { if (_paginaTexto > _tamanos.length) { _posicionCorrelativo = null; } else { _posicionCorrelativo = _limitarCorrelativo(_posicionCorrelativo!, _paginaTexto); } }
																	if (_posicionQr != null) _posicionQr = _limitarQr(_posicionQr!, _paginaFirma);
																});
															},
															pageOverlaysBuilder: (context, pageRect, page) {
																final List<Widget> overlays = [];
		
																if (_esModoVistoBueno) {
																	final posiciones = _vistosEnPagina(page.pageNumber);
																	final lado = _ladoVb * pageRect.width / page.width;
																	for (int i = 0; i < posiciones.length; i++) {
																		final pos = posiciones[i];
																		overlays.add(Positioned(
																			left: pos.dx * pageRect.width,
																			top: pos.dy * pageRect.height,
																			width: lado, height: lado,
																			child: Stack(children: [
																				Positioned.fill(child: GestureDetector(
																					onPanUpdate: _procesando ? null : (details) => setState(() {
																						final actual = _vistosEnPagina(page.pageNumber)[i];
																						final nuevo = _limitarVb(actual + Offset(details.delta.dx / pageRect.width, details.delta.dy / pageRect.height), page.pageNumber);
																						if (_vbTodas) { _vbReferencia = nuevo; } else { _vbPosiciones[page.pageNumber]![i] = nuevo; }
																					}),
																					child: MouseRegion(cursor: SystemMouseCursors.grab, child: FittedBox(child: _selloVb())),
																				)),
																				Positioned(top: 0, right: 0, child: GestureDetector(
																					onTap: _procesando ? null : () => setState(() {
																						if (_vbTodas) { _vbReferencia = null; } else { _vbPosiciones[page.pageNumber]!.removeAt(i); }
																					}),
																					child: const MouseRegion(cursor: SystemMouseCursors.click, child: Icon(Icons.cancel, color: Colors.red, size: 14)),
																				)),
																			]),
																		));
																	}
																}
																
																if (!_esModoVistoBueno && _posicionPorcentual != null && page.pageNumber == _paginaFirma) {
																	final escala = pageRect.width / page.width;
																	overlays.add(
																		Positioned(
																			left: _limitar(_posicionPorcentual!, _paginaFirma).dx * pageRect.width,
																			top: _limitar(_posicionPorcentual!, _paginaFirma).dy * pageRect.height,
																			width: _anchoFirma * escala,
																			height: _altoFirma * escala,
																			child: Stack(children: [
																				Positioned.fill(child: GestureDetector(
																					onPanUpdate: _procesando || _bloqueoWord ? null : (details) {
																						setState(() {
																							final nuevo = Offset(_posicionPorcentual!.dx + details.delta.dx / pageRect.width, _posicionPorcentual!.dy + details.delta.dy / pageRect.height);
																							_posicionPorcentual = _limitar(nuevo, _paginaFirma);
																						});
																					},
																					child: MouseRegion(
																						cursor: SystemMouseCursors.grab,
																						child: FittedBox(
																							fit: BoxFit.fill,
																							child: SelloFirmaVisual(
																								esModoVistoBueno: _esModoVistoBueno,
																								hardwareDisponible: _hardwareDisponible,
																								buscandoManual: _buscandoManual,
																								cancelandoManual: _finalizandoManual,
																								onBusquedaManual: _procesando ? null : _alternarBusquedaManual,
																								nombreFirmante: _nombreFirmante,
																								dniFirmante: _dniFirmante,
																								cargoSeleccionado: _cargoSeleccionado ?? '',
																								motivoSeleccionado: _motivoSeleccionado,
																								direccionOficina: _direccionOficina,
																								totalPaginas: _totalPaginas,
																								imagenFirmaBytes: widget.imagenFirmaBytes,
																								imagenVistoBuenoBytes: widget.imagenVistoBuenoBytes,
																								anchoFirma: _anchoFirma,
																								altoFirma: _altoFirma,
																								ladoImagen: _lado,
																							),
																						),
																					),
																				)),
																				Positioned.fill(child: IgnorePointer(child: DecoratedBox(
																					decoration: BoxDecoration(
																						border: Border.all(color: context.primaryPurple, width: 0.5),
																						borderRadius: BorderRadius.circular(2),
																					),
																				))),
																				Positioned(top: 0, left: math.max(0.0, _anchoFirma * escala * _lado / ConfigSelloFirma.anchoFirma - 14), child: GestureDetector(
																					onTap: _procesando || _bloqueoWord ? null : () => setState(() {
																						_posicionPorcentual = null;
																					}),
																					child: const MouseRegion(cursor: SystemMouseCursors.click, child: Icon(Icons.cancel, color: Colors.red, size: 14)),
																				)),
																			]),
																		),
																	);
																}
		
																if (_hayTexto && page.pageNumber == _paginaTexto) {
																	final escala = pageRect.width / page.width;
																	overlays.add(
																		Positioned(
																			left: _posicionCorrelativo!.dx * pageRect.width,
																			top: _posicionCorrelativo!.dy * pageRect.height,
																			width: _anchoCorrelativo * escala,
																			height: _altoCorrelativo * escala,
																			child: TapRegion(
																				onTapOutside: (_) {
																					if (_textoDocumentoFocus.hasFocus) _textoDocumentoFocus.unfocus();
																				},
																				child: Focus(
																					focusNode: _textoDocumentoFocus,
																					onKeyEvent: (node, event) {
																						if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
																						if (!_hayTexto || _verificandoFirmas || _procesando || _bloqueoWord || pageRect.width <= 0 || pageRect.height <= 0) return KeyEventResult.ignored;
																						final key = event.logicalKey;
																						final Offset delta;
																						if (key == LogicalKeyboardKey.arrowLeft) {
																							delta = const Offset(-1, 0);
																						} else if (key == LogicalKeyboardKey.arrowRight) {
																							delta = const Offset(1, 0);
																						} else if (key == LogicalKeyboardKey.arrowUp) {
																							delta = const Offset(0, -1);
																						} else if (key == LogicalKeyboardKey.arrowDown) {
																							delta = const Offset(0, 1);
																						} else {
																							return KeyEventResult.ignored;
																						}
																						setState(() {
																							final nuevo = _posicionCorrelativo! + Offset(delta.dx / pageRect.width, delta.dy / pageRect.height);
																							_posicionCorrelativo = _limitarCorrelativo(nuevo, _paginaTexto);
																						});
																						return KeyEventResult.handled;
																					},
																					child: GestureDetector(
																						onTap: _procesando || _bloqueoWord || _verificandoFirmas ? null : () => _textoDocumentoFocus.requestFocus(),
																						onPanStart: _procesando || _bloqueoWord || _verificandoFirmas ? null : (_) => _textoDocumentoFocus.requestFocus(),
																						onPanUpdate: _procesando || _bloqueoWord || _verificandoFirmas ? null : (details) {
																							setState(() {
																								final nuevo = Offset(_posicionCorrelativo!.dx + details.delta.dx / pageRect.width, _posicionCorrelativo!.dy + details.delta.dy / pageRect.height);
																								_posicionCorrelativo = _limitarCorrelativo(nuevo, _paginaTexto);
																							});
																						},
																						child: MouseRegion(
																					cursor: SystemMouseCursors.grab,
																					child: FittedBox(
																						fit: BoxFit.fill,
																						child: TextoDocumentoVisual(
																							texto: _correlativoCtrl.text,
																							formato: _formatoTexto,
																							ancho: _anchoCorrelativo,
																							alto: _altoCorrelativo,
																						),
																					),
																				),
																					),
																				),
																			),
																		),
																	);
																}
		
																if (_urlAnexos != null && _posicionQr != null && page.pageNumber == _paginaFirma) {
																	final escala = pageRect.width / page.width;
																	overlays.add(
																		Positioned(
																			left: _posicionQr!.dx * pageRect.width,
																			top: _posicionQr!.dy * pageRect.height,
																			width: QrVisual.ancho * escala,
																			height: QrVisual.alto * escala,
																			child: GestureDetector(
																				onPanUpdate: (details) {
																					setState(() {
																						final nuevo = Offset(_posicionQr!.dx + details.delta.dx / pageRect.width, _posicionQr!.dy + details.delta.dy / pageRect.height);
																						_posicionQr = _limitarQr(nuevo, _paginaFirma);
																					});
																				},
																				child: MouseRegion(
																					cursor: SystemMouseCursors.grab,
																					child: FittedBox(
																						fit: BoxFit.contain,
																						child: QrVisual(url: _urlAnexos!, resaltadoRojo: false),
																					),
																				),
																			),
																		),
																	);
																}
		
																for (final nota in _notas.where((n) => !n.oculta && n.pagina == page.pageNumber)) {
															overlays.add(Positioned(left: nota.x * pageRect.width, top: nota.y * pageRect.height, child: Tooltip(message: nota.texto, child: CircleAvatar(radius: 10, backgroundColor: context.primaryPurple, child: const Icon(Icons.question_mark, size: 14, color: Colors.white)))));
														}
														return overlays;
															},
														),
													),
												widgetFantasma,
												qrFantasma,
		
												if (_totalPaginas > 1)
													Positioned(
														top: 12,
														left: 0,
														right: 0,
														child: Center(
															child: Material(
																color: context.surfaceWhite,
																elevation: 3,
																borderRadius: BorderRadius.circular(context.radiusPill),
																child: Padding(
																	padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
																	child: Row(
																		mainAxisSize: MainAxisSize.min,
																		children: [
																			IconButton(
																				onPressed: _paginaFirma > 1 ? () {
																					setState(() {
																						_paginaFirma = 1;
																						_paginaCtrl.text = '1';
																						if (_posicionPorcentual != null) _posicionPorcentual = _limitar(_posicionPorcentual!, 1);

																						if (_posicionQr != null) _posicionQr = _limitarQr(_posicionQr!, 1);
																					});
																					_irAPagina(1);
																				} : null,
																				icon: const Icon(Icons.first_page_rounded, size: 20),
																				padding: EdgeInsets.zero,
																				constraints: const BoxConstraints(minWidth: 32),
																				color: context.textDark,
																				tooltip: 'Ir al inicio',
																			),
																			IconButton(
																				onPressed: _paginaFirma > 1 ? () => _cambiarPagina(-1) : null,
																				icon: const Icon(Icons.chevron_left_rounded, size: 20),
																				padding: EdgeInsets.zero,
																				constraints: const BoxConstraints(minWidth: 32),
																				color: context.textDark,
																			),
																			Padding(
																				padding: const EdgeInsets.symmetric(horizontal: 8),
																				child: Row(
																					children: [
																						Text('Página', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: context.textGrey)),
																						const SizedBox(width: 8),
																						Container(
																							width: 36,
																							height: 28,
																							decoration: BoxDecoration(color: context.surfaceGrey, borderRadius: BorderRadius.circular(context.radiusSm)),
																							alignment: Alignment.center,
																							child: TextField(
																								controller: _paginaCtrl,
																								textAlign: TextAlign.center,
																								style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: context.textDark),
																								decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.zero, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none),
																								onSubmitted: _irAPaginaInput,
																							),
																						),
																						const SizedBox(width: 8),
																						Text('de $_totalPaginas', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: context.textGrey)),
																					],
																				),
																			),
																			IconButton(
																				onPressed: _paginaFirma < _totalPaginas ? () => _cambiarPagina(1) : null,
																				icon: const Icon(Icons.chevron_right_rounded, size: 20),
																				padding: EdgeInsets.zero,
																				constraints: const BoxConstraints(minWidth: 32),
																				color: context.textDark,
																			),
																			IconButton(
																				onPressed: _paginaFirma < _totalPaginas ? () {
																					setState(() {
																						_paginaFirma = _totalPaginas;
																						_paginaCtrl.text = _totalPaginas.toString();
																						if (_posicionPorcentual != null) _posicionPorcentual = _limitar(_posicionPorcentual!, _totalPaginas);

																						if (_posicionQr != null) _posicionQr = _limitarQr(_posicionQr!, _totalPaginas);
																					});
																					_irAPagina(_totalPaginas);
																				} : null,
																				icon: const Icon(Icons.last_page_rounded, size: 20),
																				padding: EdgeInsets.zero,
																				constraints: const BoxConstraints(minWidth: 32),
																				color: context.textDark,
																				tooltip: 'Ir al final',
																			),
																		],
																	),
																),
															),
														),
													),
		
												Positioned.fill(
													child: DragTarget<Uint8List>(
														onAcceptWithDetails: (details) { if (!_bloqueoWord) _alSoltar(details); },
														builder: (context, candidateData, rejectedData) {
															return IgnorePointer(child: Container(color: candidateData.isNotEmpty ? context.primaryPurple.withValues(alpha: 0.05) : Colors.transparent));
														},
													),
												),
		
												Positioned.fill(
													child: DragTarget<_ArrastreCorrelativo>(
														onAcceptWithDetails: (details) { if (!_bloqueoWord) _alSoltarCorrelativo(details); },
														builder: (context, candidateData, rejectedData) {
															return IgnorePointer(child: Container(color: candidateData.isNotEmpty ? Colors.black.withValues(alpha: 0.05) : Colors.transparent));
														},
													),
												),
		
												Positioned.fill(
													child: DragTarget<_ArrastreQr>(
														onAcceptWithDetails: (details) { if (!_bloqueoWord) _alSoltarQr(details); },
														builder: (context, candidateData, rejectedData) {
															return IgnorePointer(child: Container(color: candidateData.isNotEmpty ? Colors.black.withValues(alpha: 0.05) : Colors.transparent));
														},
													),
												),
		
												Positioned.fill(child: DragTarget<Nota>(
													onWillAcceptWithDetails: (_) => !_bloqueoWord && !_procesando && !_guardandoNota,
													onAcceptWithDetails: _alSoltarNota,
													builder: (context, candidates, rejected) => IgnorePointer(child: Container(color: candidates.isEmpty ? Colors.transparent : Colors.black.withValues(alpha: 0.05))),
												)),
												if (_bloqueoWord)
													Positioned.fill(child: BloqueoWord(actualizando: _actualizandoWord, incierto: _estadoWord == 'incierto', ocupado: _abriendoWord || _cerrandoWord, onCerrar: _forzarCierreWord)),
												Positioned(
													top: 12,
													right: 12,
													child: Column(
														children: [
															BotonAbrirExterno(esWord: _esWord, ruta: widget.rutaArchivoOriginal, habilitado: !_procesando, editarWord: _editarWord, pdfTemporal: _recortado ? _documentoUnido : null),
															const SizedBox(height: 8),
															if (!_documentoYaFirmado) BotonRecortar(habilitado: _puedeRecortar, recortado: _recortado, onTap: _recortarDocumento),
															const SizedBox(height: 8),
															BotonImprimir(bytes: _documentoUnido, habilitado: !_procesando && !_bloqueoWord),
															const SizedBox(height: 8),
															BotonZoom(icono: Icons.sticky_note_2_outlined, tooltip: 'Notas', onTap: () { setState(() => _mostrarNotas = !_mostrarNotas); if (_mostrarNotas && !_guardandoNota) _cargarNotas(); }),
															const SizedBox(height: 8),
															BotonZoom(icono: Icons.add_rounded, tooltip: 'Acercar', onTap: () { if (_pdfController.isReady) _pdfController.zoomUp(); }),
															const SizedBox(height: 8),
															BotonZoom(icono: Icons.remove_rounded, tooltip: 'Alejar', onTap: () { if (_pdfController.isReady) _pdfController.zoomDown(); }),
															const SizedBox(height: 8),
															BotonZoom(icono: Icons.fit_screen_rounded, tooltip: 'Ajustar página', onTap: () { _irAPagina(_pdfController.pageNumber ?? 1); }),
														],
													),
												),
												Positioned(
													bottom: 24,
													left: 0,
													right: 0,
													child: Center(
														child: Row(
															mainAxisSize: MainAxisSize.min,
															children: [

																// FloatingActionButton(
																	// // ======================================================
																	// // BOTÓN DOCUMENTOS REFERENCIALES: NO COMENTAR AÚN
																	// // ======================================================
																	// heroTag: 'btn_ref',
																	// FUNCION COMENTADA PARA ACTIVARLA DESPUES CUANDO SE REQUIERA
																	// onPressed: _procesando ? null : _agregarReferencial,
																	// backgroundColor: context.primaryPurple,
																	// foregroundColor: Colors.white,
																	// tooltip: _procesando ? 'Verificando documento...' : 'Añadir documento referencial',
																	// child: _procesando
																			// ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
																			// : const Icon(Icons.attach_file_rounded),
																// ),
																// const SizedBox(width: 16),



																if (!_documentoYaFirmado) FloatingActionButton(
																			// ======================================================
																	// BOTÓN ANEXOS: NO COMENTAR AÚN
																// ======================================================
																	heroTag: 'btn_anexos',
																	onPressed: (_procesando || _cargandoAnexos || _documentoYaFirmado) ? null : _abrirAnexos,
																	backgroundColor: context.primaryPurple,
																	foregroundColor: Colors.white,
																	tooltip: _documentoYaFirmado ? 'Documento ya firmado' : 'Añadir documento referencial',
																	child: _cargandoAnexos ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.cloud_upload_rounded),
																),
															],
														),
													),
												),
											],
										),
									),
								),
								if (_anexoSeleccionado != null)
									VisorAnexo(key: ValueKey(_anexoSeleccionado!.path), archivo: _anexoSeleccionado!)
								else
									const SizedBox.shrink(),
							],
						),
					),
					if (_anexoSeleccionado != null)
						Container(
							width: 300,
							color: context.surfaceWhite,
							padding: const EdgeInsets.all(24),
							child: Column(
								crossAxisAlignment: CrossAxisAlignment.stretch,
								children: [
									const Icon(Icons.lock_outline, size: 36),
									const SizedBox(height: 16),
									const Text('Modo solo lectura', textAlign: TextAlign.center),
									const SizedBox(height: 12),
									const Text('Selecciona el documento principal para continuar con la firma.'),
									const Spacer(),
									const ElevatedButton(onPressed: null, child: Text('Confirmar firma')),
									TextButton(onPressed: () => setState(() => _anexoSeleccionado = null), child: const Text('Volver al documento principal')),
								],
							),
						)
					else if (_verificandoFirmas || _errorVerificacionFirmas)
						Container(width: 300, color: context.surfaceWhite, padding: const EdgeInsets.all(24), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
							if (_verificandoFirmas) ...[
								CircularProgressIndicator(color: context.primaryPurple),
								const SizedBox(height: 16),
								const Text('Comprobando documento...', textAlign: TextAlign.center),
							] else ...[
								const Text('No se pudo comprobar el documento.', textAlign: TextAlign.center),
								TextButton(onPressed: _procesando ? null : _verificarSiFirmado, child: const Text('Reintentar')),
							],
							TextButton(onPressed: _procesando ? null : () => Navigator.of(context).pop(null), child: const Text('Cancelar')),
						]))
					else
					SizedBox(width: 300, child: Stack(fit: StackFit.expand, children: [
					Container(
						width: 300,
						decoration: BoxDecoration(color: context.surfaceWhite, border: Border(left: BorderSide(color: context.borderColor))),
						child: Column(
							children: [
								Expanded(
									child: AbsorbPointer(absorbing: _bloqueoWord || _procesando, child: SingleChildScrollView(
										padding: const EdgeInsets.all(24),
										child: Column(
											crossAxisAlignment: CrossAxisAlignment.stretch,
											children: [
												Text('Firma del documento', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: context.textDark)),
												const SizedBox(height: 24),
												Container(
													padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
													decoration: BoxDecoration(color: context.surfaceGrey, borderRadius: BorderRadius.circular(context.radiusMd), border: Border.all(color: context.borderColor)),
													child: Row(
														mainAxisAlignment: MainAxisAlignment.spaceBetween,
														children: [
															IconButton(icon: const Icon(Icons.chevron_left_rounded, size: 20), color: context.textDark, onPressed: _documentoYaFirmado || _verificandoFirmas ? null : () => _alternarModo(!_esModoVistoBueno)),
															Text(_esModoVistoBueno ? 'Visto Bueno' : 'Firma', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: context.textDark)),
															IconButton(icon: const Icon(Icons.chevron_right_rounded, size: 20), color: context.textDark, onPressed: _documentoYaFirmado || _verificandoFirmas ? null : () => _alternarModo(!_esModoVistoBueno)),
														],
													),
												),
												const SizedBox(height: 16),
												Center(
													child: Draggable<Uint8List>(
														data: widget.imagenFirmaBytes,
														dragAnchorStrategy: (draggable, context, position) => _esModoVistoBueno ? const Offset(_ladoVb / 2, _ladoVb / 2) : Offset(_anchoFirma / 2, _altoFirma / 2),
														feedback: Material(color: Colors.transparent, child: Opacity(opacity: 0.85, child: _esModoVistoBueno ? _selloVb() : DecoratedBox(position: DecorationPosition.foreground, decoration: BoxDecoration(border: Border.all(color: context.primaryPurple, width: 0.5), borderRadius: BorderRadius.circular(2)), child: SelloFirmaVisual(esModoVistoBueno: _esModoVistoBueno, hardwareDisponible: _hardwareDisponible, nombreFirmante: _nombreFirmante, dniFirmante: _dniFirmante, cargoSeleccionado: _cargoSeleccionado ?? '', motivoSeleccionado: _motivoSeleccionado, direccionOficina: _direccionOficina, totalPaginas: _totalPaginas, imagenFirmaBytes: widget.imagenFirmaBytes, imagenVistoBuenoBytes: widget.imagenVistoBuenoBytes, anchoFirma: _anchoFirma, altoFirma: _altoFirma, ladoImagen: _lado)))),
														childWhenDragging: Opacity(opacity: 0.3, child: Image.memory(_esModoVistoBueno ? widget.imagenVistoBuenoBytes : widget.imagenFirmaBytes, width: 50, height: 50)),
														child: Container(
															padding: const EdgeInsets.all(8),
															decoration: BoxDecoration(color: context.surfaceGrey, borderRadius: BorderRadius.circular(context.radiusMd), border: Border.all(color: context.borderColor)),
															child: Column(
																children: [
																	Image.memory(_esModoVistoBueno ? widget.imagenVistoBuenoBytes : widget.imagenFirmaBytes, width: 50, height: 50),
																	const SizedBox(height: 8),
																	Text('Arrastra el sello hacia\nel documento', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: context.textGrey, fontWeight: FontWeight.w500)),
																],
															),
														),
													),
												),
												const SizedBox(height: 16),
												Text(_esModoVistoBueno ? 'Motivo de rúbrica' : 'Motivo de firma', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: context.textDark)),
												const SizedBox(height: 4),
												DropdownButtonFormField<String>(
													value: _motivoSeleccionado,
													isExpanded: true,
													decoration: InputDecoration(contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), border: OutlineInputBorder(borderRadius: BorderRadius.circular(8))),
													items: (_esModoVistoBueno ? _motivosVbDisponibles : _motivosFirmaDisponibles).map((m) => DropdownMenuItem(value: m, child: Text(m, style: const TextStyle(fontSize: 12)))).toList(),
													onChanged: (val) { if (val != null) setState(() => _motivoSeleccionado = val); },
												),
												if (_esModoVistoBueno) ...[
													const SizedBox(height: 12),
													Text('Siglas del visto bueno', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: context.textDark)),
													const SizedBox(height: 4),
													DropdownButtonFormField<String>(
														value: _siglaVbSeleccionada,
														isExpanded: true,
														decoration: InputDecoration(contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), border: OutlineInputBorder(borderRadius: BorderRadius.circular(8))),
														hint: const Text('Seleccionar siglas', style: TextStyle(fontSize: 12)),
														items: _siglasVbDisponibles.map((s) => DropdownMenuItem(value: s, child: Text(s, style: const TextStyle(fontSize: 12)))).toList(),
														onChanged: _procesando || _siglasVbDisponibles.isEmpty ? null : (val) {
															if (val != null) setState(() => _siglaVbSeleccionada = val);
														},
													),
												],
												if (_cargosDisponibles.isNotEmpty && !_esModoVistoBueno) ...[
													const SizedBox(height: 12),
													Text('Cargo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: context.textDark)),
													const SizedBox(height: 4),
													DropdownButtonFormField<String>(
														value: _cargoSeleccionado,
														isExpanded: true,
														decoration: InputDecoration(contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), border: OutlineInputBorder(borderRadius: BorderRadius.circular(8))),
														items: _cargosDisponibles.map((c) => DropdownMenuItem(value: c, child: Text(c, style: const TextStyle(fontSize: 12)))).toList(),
														onChanged: (val) { setState(() => _cargoSeleccionado = val); },
													),
												],
												if (!_documentoYaFirmado) ...[
													const SizedBox(height: 16),
													TextFieldTapRegion(
														child: Container(
															padding: const EdgeInsets.all(12),
															decoration: BoxDecoration(color: context.surfaceGrey, borderRadius: BorderRadius.circular(context.radiusMd), border: Border.all(color: context.borderColor)),
															child: Column(
																crossAxisAlignment: CrossAxisAlignment.start,
																children: [
																	Row(
																		mainAxisAlignment: MainAxisAlignment.spaceBetween,
																		children: [
																			Text('Añadir texto', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.textDark)),
																			Row(children: [
																				if (_correlativoCtrl.text.isNotEmpty)
																					IconButton(
																						onPressed: () { setState(() { _correlativoCtrl.clear(); _posicionCorrelativo = null; }); },
																						icon: const Icon(Icons.close_rounded, size: 18, color: Colors.red),
																						padding: EdgeInsets.zero,
																						constraints: const BoxConstraints(),
																						tooltip: 'Quitar texto',
																					),
																				const SizedBox(width: 8),
																			]),
																		],
																	),
																	const SizedBox(height: 8),
																	if (_correlativoCtrl.text.isNotEmpty)
																		Center(
																			child: Draggable<_ArrastreCorrelativo>(
														data: _ArrastreCorrelativo(_correlativoCtrl.text),
																				dragAnchorStrategy: (draggable, context, position) => Offset(_anchoCorrelativo / 2, _altoCorrelativo / 2),
																				feedback: Material(color: Colors.transparent, child: Opacity(opacity: 0.85, child: TextoDocumentoVisual(texto: _correlativoCtrl.text, formato: _formatoTexto, ancho: _anchoCorrelativo, alto: _altoCorrelativo))),
																				childWhenDragging: Opacity(opacity: 0.3, child: Icon(Icons.drag_indicator, color: context.textGrey)),
																				child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220, maxHeight: 150), child: FittedBox(fit: BoxFit.scaleDown, child: TextoDocumentoVisual(texto: _correlativoCtrl.text, formato: _formatoTexto, ancho: _anchoCorrelativo, alto: _altoCorrelativo))),
																			),
																		),
																	const SizedBox(height: 8),
																	TextField(
																	key: const ValueKey('entrada_texto_documento'),
																	focusNode: _textoFocus,
																		controller: _correlativoCtrl,
																		maxLines: _textoExpandido ? 5 : 1,
																		onTap: () {
																	if (!_textoExpandido) setState(() => _textoExpandido = true);
																},
																onTapOutside: (_) {
																	_textoFocus.unfocus();
																	if (_textoExpandido && _correlativoCtrl.text.isEmpty) {
																		setState(() => _textoExpandido = false);
																	}
																},
																		decoration: InputDecoration(hintText: 'Escribe un texto...', filled: true, fillColor: context.surfaceWhite, isDense: true, counterText: '', contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), border: OutlineInputBorder(borderRadius: BorderRadius.circular(8))),
																		style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
																		onChanged: (val) { setState(() { if (val.trim().isEmpty) { _posicionCorrelativo = null; } else if (_posicionCorrelativo != null) { _posicionCorrelativo = _limitarCorrelativo(_posicionCorrelativo!, _paginaTexto); } }); },
																	),
																	if (_textoExpandido)
																		FormatoTextoPanel(formato: _formatoTexto, habilitado: !_procesando, onChanged: (formato) {
																			setState(() { _formatoTexto = formato; if (_posicionCorrelativo != null) _posicionCorrelativo = _limitarCorrelativo(_posicionCorrelativo!, _paginaTexto); });
																		}),
																],
															),
														),
													),
												],
												const Divider(height: 32),
												if (_esModoVistoBueno) ...[
													GestureDetector(
														behavior: HitTestBehavior.opaque,
														onTap: _procesando ? null : () => setState(() { _vbTodas = !_vbTodas; _reiniciarVb(); }),
														child: Container(
															padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
															decoration: BoxDecoration(color: context.surfaceGrey, borderRadius: BorderRadius.circular(context.radiusMd), border: Border.all(color: context.borderColor)),
															child: Row(children: [
																Icon(Icons.layers_outlined, size: 20, color: context.textDark),
																const SizedBox(width: 8),
																Expanded(child: Text('Visto bueno en todas las páginas', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.textDark))),
																Switch(value: _vbTodas, activeColor: context.primaryPurple, onChanged: _procesando ? null : (val) => setState(() { _vbTodas = val; _reiniciarVb(); })),
															]),
														),
													),
													const SizedBox(height: 16),
												],
												if (!_documentoYaFirmado) GestureDetector(
													behavior: HitTestBehavior.opaque,
													onTap: () => setState(() => _foliarDocumento = !_foliarDocumento),
													child: Container(
														padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
														decoration: BoxDecoration(color: context.surfaceGrey, borderRadius: BorderRadius.circular(context.radiusMd), border: Border.all(color: context.borderColor)),
														child: Row(
															mainAxisAlignment: MainAxisAlignment.spaceBetween,
															children: [
																Row(children: [
																	Icon(Icons.format_list_numbered_rounded, size: 20, color: context.textDark),
																	const SizedBox(width: 8),
																	Text('Foliar documento', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.textDark)),
																]),
																Switch(value: _foliarDocumento, activeColor: context.primaryPurple, onChanged: (val) => setState(() => _foliarDocumento = val)),
															],
														),
													),
												),
												if (_esModoVistoBueno) ...[
													const SizedBox(height: 16),
													Tooltip(
														message: _esWord ? 'Guardar el visto bueno como PDF o mantener el Word' : 'El documento ya está en formato PDF',
														child: GestureDetector(
															behavior: HitTestBehavior.opaque,
															onTap: !_esWord || _procesando || _hayTexto ? null : () => setState(() => _convertirVbAPdf = !_convertirVbAPdf),
															child: Container(
																padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
																decoration: BoxDecoration(color: context.surfaceGrey, borderRadius: BorderRadius.circular(context.radiusMd), border: Border.all(color: context.borderColor)),
																child: Row(children: [
																	Icon(Icons.picture_as_pdf_outlined, size: 20, color: context.textDark),
																	const SizedBox(width: 8),
																	Expanded(child: Text('Convertir a PDF', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.textDark))),
																	Switch(value: !_esWord || _convertirVbAPdf || _hayTexto, activeColor: context.primaryPurple, onChanged: !_esWord || _procesando || _hayTexto ? null : (val) => setState(() => _convertirVbAPdf = val)),
																]),
															),
														),
													),
												],
												if (_urlAnexos != null) ...[
													const SizedBox(height: 16),
													Container(
														padding: const EdgeInsets.all(12),
														decoration: BoxDecoration(color: context.surfaceGrey, borderRadius: BorderRadius.circular(context.radiusMd), border: Border.all(color: context.borderColor)),
														child: Column(
															crossAxisAlignment: CrossAxisAlignment.start,
															children: [
																Text('Anexos en la Nube', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.textDark)),
																const SizedBox(height: 8),
																Center(
																	child: Draggable<_ArrastreQr>(
													data: _ArrastreQr(_urlAnexos!),
																		dragAnchorStrategy: (draggable, context, position) => const Offset(QrVisual.ancho / 2, QrVisual.alto / 2),
																		feedback: Material(color: Colors.transparent, child: Opacity(opacity: 0.85, child: QrVisual(url: _urlAnexos!, resaltadoRojo: false))),
																		childWhenDragging: Opacity(opacity: 0.3, child: QrVisual(url: _urlAnexos!, resaltadoRojo: false)),
																		child: QrVisual(
																			url: _urlAnexos!,
																			resaltadoRojo: _posicionQr == null,
																		),
																	),
																),
																if (_posicionQr == null)
																	Padding(
																		padding: const EdgeInsets.only(top: 8),
																		child: Text(
																			'Arrastra el QR al documento',
																			style: TextStyle(color: context.errorRed, fontSize: 12),
																			textAlign: TextAlign.center,
																		),
																	),
															],
														),
													),
												],
											],
										),
									),
									),
								),
								Container(
									padding: const EdgeInsets.all(24),
									decoration: BoxDecoration(border: Border(top: BorderSide(color: context.borderColor))),
									child: Column(
										mainAxisSize: MainAxisSize.min,
										children: [
											ElevatedButton(
												onPressed: (_verificandoFirmas || (!_soloTexto && _buscandoManual) || _tamanos.isEmpty || _procesando || _bloqueoWord || _wordDesactualizado || _actualizandoWord || _cargandoAnexos || _reinicioPendiente || (!_haySello && !_hayTexto) || (!_soloTexto && !_esModoVistoBueno && !_hardwareDisponible) || ((_sesionAnexos != null || _anexosPendientes.isNotEmpty) && _urlAnexos == null) || (_urlAnexos != null && _posicionQr == null)) ? null : _confirmar,
												style: ElevatedButton.styleFrom(backgroundColor: context.primaryPurple, foregroundColor: Colors.white, elevation: 0, minimumSize: const Size.fromHeight(56), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.radiusPill))),
												child: _procesando
														? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
														: Column(
																mainAxisAlignment: MainAxisAlignment.center,
																children: [
																	if (!_haySello) const Text('Modificar documento') else ...[Text(_esModoVistoBueno ? 'Confirmar' : 'Confirmar firma', style: const TextStyle(fontSize: 14, height: 1.1, fontWeight: FontWeight.w500)),
																	Text(_esModoVistoBueno ? 'Visto Bueno' : 'digital', style: const TextStyle(fontSize: 14, height: 1.1, fontWeight: FontWeight.w700)),],
																],
															),
											),
											const SizedBox(height: 8),
											TextButton(onPressed: (_procesando || _cargandoAnexos) ? null : () => Navigator.of(context).pop(null), style: TextButton.styleFrom(foregroundColor: context.textGrey, minimumSize: const Size.fromHeight(40)), child: const Text('Cancelar')),
										],
									),
								),
							],
						),
					),
					if (_mostrarNotas) Positioned(top: 12, left: 8, right: 8, bottom: 12, child: NotasFlotante(
						notas: _notas.where((n) => !n.oculta).toList(), controller: _notaCtrl,
						habilitado: widget.rutaArchivoOriginal != null && _hashNotas != null && !_guardandoNota && !_cargandoNotas && !_procesando,
						puedeArrastrar: !_bloqueoWord, cargando: _cargandoNotas,
						onCerrar: () => setState(() => _mostrarNotas = false), onEliminar: _ocultarNota, onIrPagina: _irAPagina,
					)),
					])),
				],
			),
			),
		);
	}
}
