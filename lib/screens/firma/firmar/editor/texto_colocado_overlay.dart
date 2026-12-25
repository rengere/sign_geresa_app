import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';
import 'texto_documento_visual.dart';

/// Un texto colocado sobre una página del visor.
///
/// - Clic sobre las letras: se edita ahí mismo, con el cursor donde se hizo clic.
/// - Clic o arrastre en el resto del cuadro: se selecciona y se mueve.
/// - Con el cuadro seleccionado, las flechas lo mueven píxel a píxel.
///
/// Debe usarse con `key: ValueKey(texto.id)` para que el estado de edición
/// acompañe siempre a su propio texto.
class TextoColocadoOverlay extends StatefulWidget {
	final TextoColocado texto;
	final Size pagina; // Tamaño de la página en pantalla.
	final double escala; // Píxeles de pantalla por punto PDF.
	final bool seleccionado, bloqueado;
	final FocusNode focoSeleccion;
	final VoidCallback onSeleccionar;
	final ValueChanged<Offset> onMover; // Desplazamiento relativo a la página.
	final ValueChanged<String> onTextoCambiado;
	final VoidCallback onVacio; // Se terminó de editar y quedó en blanco.

	const TextoColocadoOverlay({
		super.key,
		required this.texto,
		required this.pagina,
		required this.escala,
		required this.seleccionado,
		required this.bloqueado,
		required this.focoSeleccion,
		required this.onSeleccionar,
		required this.onMover,
		required this.onTextoCambiado,
		required this.onVacio,
	});

	@override
	State<TextoColocadoOverlay> createState() => _TextoColocadoOverlayState();
}

class _TextoColocadoOverlayState extends State<TextoColocadoOverlay> {
	static const double _anchoCursor = 1;
	// El campo editable reserva este espacio extra para dibujar el cursor.
	static const double _reservaCursor = _anchoCursor + 1;

	final TextEditingController _controlador = TextEditingController();
	final FocusNode _foco = FocusNode(debugLabel: 'Edición de texto en PDF');
	bool _editando = false;

	@override
	void initState() {
		super.initState();
		_foco.addListener(_alCambiarFoco);
	}

	@override
	void didUpdateWidget(covariant TextoColocadoOverlay oldWidget) {
		super.didUpdateWidget(oldWidget);
		// Si empieza una firma o se bloquea el Word, se deja de editar.
		if (widget.bloqueado && _editando) _foco.unfocus();
	}

	@override
	void dispose() {
		// Puede desmontarse en plena edición (p. ej. la página salió de la vista).
		if (_editando && _controlador.text.trim().isEmpty) {
			final avisar = widget.onVacio;
			WidgetsBinding.instance.addPostFrameCallback((_) => avisar());
		}
		_foco.removeListener(_alCambiarFoco);
		_foco.dispose();
		_controlador.dispose();
		super.dispose();
	}

	void _alCambiarFoco() {
		if (!mounted || _foco.hasFocus || !_editando) return;
		setState(() => _editando = false);
		if (_controlador.text.trim().isEmpty) widget.onVacio();
	}

	void _editar(Offset puntoClic) {
		final t = widget.texto;
		_controlador.value = TextEditingValue(
			text: t.texto,
			selection: TextSelection.collapsed(offset: TextoDocumentoVisual.posicionEnTexto(t.medida, t.texto, t.formato, puntoClic)),
		);
		setState(() => _editando = true);
		WidgetsBinding.instance.addPostFrameCallback((_) {
			if (mounted && _editando) _foco.requestFocus();
		});
	}

	KeyEventResult _alPulsarTecla(FocusNode node, KeyEvent event) {
		if (!widget.seleccionado || (event is! KeyDownEvent && event is! KeyRepeatEvent)) return KeyEventResult.ignored;
		final tecla = event.logicalKey;
		if (_editando) {
			// Escape solo termina la edición; no debe llegar a cerrar el editor.
			if (tecla != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
			widget.focoSeleccion.requestFocus();
			return KeyEventResult.handled;
		}
		if (widget.bloqueado) return KeyEventResult.ignored;
		final Offset paso;
		if (tecla == LogicalKeyboardKey.arrowLeft) {
			paso = const Offset(-1, 0);
		} else if (tecla == LogicalKeyboardKey.arrowRight) {
			paso = const Offset(1, 0);
		} else if (tecla == LogicalKeyboardKey.arrowUp) {
			paso = const Offset(0, -1);
		} else if (tecla == LogicalKeyboardKey.arrowDown) {
			paso = const Offset(0, 1);
		} else {
			return KeyEventResult.ignored;
		}
		_mover(paso);
		return KeyEventResult.handled;
	}

	void _mover(Offset pixeles) {
		if (widget.pagina.isEmpty) return;
		widget.onMover(Offset(pixeles.dx / widget.pagina.width, pixeles.dy / widget.pagina.height));
	}

	void _seleccionar() {
		widget.onSeleccionar();
		if (!_editando) widget.focoSeleccion.requestFocus();
	}

	@override
	Widget build(BuildContext context) {
		final t = widget.texto;
		final medida = t.medida;
		return Positioned(
			left: t.posicion.dx * widget.pagina.width,
			top: t.posicion.dy * widget.pagina.height,
			width: medida.width * widget.escala,
			height: medida.height * widget.escala,
			// El cuadro y su campo forman un mismo grupo: un clic dentro no cuenta como
			// "afuera". Las propiedades de la región no cambian nunca: alternar
			// `enabled` aquí hace fallar una aserción de Flutter.
			child: TapRegion(
				groupId: this,
				onTapOutside: (_) {
					if (widget.seleccionado && widget.focoSeleccion.hasFocus) widget.focoSeleccion.unfocus();
				},
				child: Focus(
					focusNode: widget.seleccionado ? widget.focoSeleccion : null,
					onKeyEvent: _alPulsarTecla,
					child: GestureDetector(
						behavior: HitTestBehavior.opaque,
						onTapUp: widget.bloqueado ? null : (details) {
							final punto = details.localPosition / widget.escala;
							widget.onSeleccionar();
							if (_editando) return;
							if (TextoDocumentoVisual.glyphRect(medida, t.texto, t.formato).contains(punto)) {
								_editar(punto);
							} else {
								widget.focoSeleccion.requestFocus();
							}
						},
						onPanStart: widget.bloqueado ? null : (_) => _seleccionar(),
						onPanUpdate: widget.bloqueado ? null : (details) => _mover(details.delta),
						child: MouseRegion(
							cursor: SystemMouseCursors.basic,
							child: FittedBox(
								fit: BoxFit.fill,
								child: SizedBox(
									width: medida.width,
									height: medida.height,
									child: Stack(children: [
										Positioned.fill(child: TextoDocumentoVisual(
											texto: t.texto, formato: t.formato, ancho: medida.width, alto: medida.height,
											mostrarTexto: !_editando, resaltado: _editando,
										)),
										if (_editando)
											// Mismo origen y mismo ancho útil que el texto pintado.
											Positioned(
												left: TextoDocumentoVisual.margen,
												top: 0,
												bottom: 0,
												width: medida.width - TextoDocumentoVisual.margen * 2 + _reservaCursor,
												child: Align(alignment: Alignment.centerLeft, child: _campo(context)),
											)
										else
											Positioned.fromRect(
												rect: TextoDocumentoVisual.glyphRect(medida, t.texto, t.formato),
												child: const MouseRegion(cursor: SystemMouseCursors.text),
											),
									]),
								),
							),
						),
					),
				),
			),
		);
	}

	Widget _campo(BuildContext context) => MediaQuery.withNoTextScaling(
		child: TextField(
			groupId: this,
			controller: _controlador,
			focusNode: _foco,
			readOnly: widget.bloqueado,
			maxLines: null,
			textAlign: widget.texto.formato.alineacion,
			style: TextoDocumentoVisual.estilo(widget.texto.formato),
			strutStyle: StrutStyle.disabled,
			cursorWidth: _anchoCursor,
			cursorColor: context.primaryPurple,
			scrollPadding: EdgeInsets.zero,
			// Sin InputDecorator: así el tema de la app no añade borde ni relleno.
			decoration: null,
			onChanged: widget.onTextoCambiado,
		),
	);
}