import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';
import 'package:firmador_geresa/services/update_service.dart';

class UpdateButton extends StatefulWidget {
	const UpdateButton({super.key});
	@override
	State<UpdateButton> createState() => _UpdateButtonState();
}

class _UpdateButtonState extends State<UpdateButton> with SingleTickerProviderStateMixin {
	late final AnimationController _pulso;
	Timer? _timer;
	List<ActualizacionModulo> _nuevas = [];
	bool _revisando = false, _instalando = false;
	@override
	void initState() {
		super.initState();
		_pulso = AnimationController(vsync:this,duration:const Duration(milliseconds:1400))..repeat(reverse:true);
		unawaited(_revisar());
		_timer = Timer.periodic(const Duration(minutes:30), (_) => _revisar());
	}
	@override
	void dispose() {
		_timer?.cancel();
		_pulso.dispose();
		super.dispose();
	}
	Future<void> _revisar() async {
		if (_revisando || _instalando) return;
		_revisando = true;
		try {
			final nuevas = await UpdateService.revisar();
			if (mounted && !_instalando) setState(() => _nuevas = nuevas);
		} finally { _revisando = false; }
	}
	Future<void> _alPresionar() async {
		if (_instalando || _nuevas.isEmpty) return;
		final modulos = List<ActualizacionModulo>.of(_nuevas);
		final confirmar = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
			backgroundColor:ctx.surfaceWhite,
			title:const Text('Actualizaciones disponibles'),
			content:SizedBox(width:440,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
				for (final m in modulos) Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
					Row(children:[Icon(m.criptografico ? Icons.security : Icons.desktop_windows_rounded,color:ctx.primaryPurple),const SizedBox(width:10),Expanded(child:Text(m.nombre,style:Theme.of(ctx).textTheme.titleMedium))]),
					const SizedBox(height:12),
					Row(children:[Expanded(child:Column(children:[const Text('Versión instalada'),Text(m.actual,style:Theme.of(ctx).textTheme.headlineSmall)])),const Icon(Icons.arrow_forward),Expanded(child:Column(children:[const Text('Nueva versión'),Text(m.nueva,style:Theme.of(ctx).textTheme.headlineSmall?.copyWith(color:ctx.primaryPurple))]))]),
					if (m.notas.trim().isNotEmpty) ...[const SizedBox(height:12),Text(m.notas.split('\n').where((l)=>!l.contains('github.com') && !l.contains('Full Changelog')).join('\n').trim())],
				]))),
				const SizedBox(height:12),
				const Text('Guarda tus documentos y termina las operaciones de firma antes de continuar. La aplicación se reiniciará.'),
			]))),
			actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),ElevatedButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Actualizar'))],
		));
		if (confirmar != true || !mounted) return;
		setState(()=>_instalando=true);
		final progreso = ValueNotifier<double?>(null);
		final etapa = ValueNotifier<String>('Preparando actualización');
		final nav = Navigator.of(context,rootNavigator:true);
		final dialogo = showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>PopScope(
			canPop:false,
			child:_DialogoProgreso(progreso:progreso, etapa:etapa),
		));
		try {
			await UpdateService.instalar(modulos,(texto,valor){etapa.value=texto;progreso.value=valor;});
		} catch(e) {
			nav.pop();
			await dialogo;
			if (mounted) await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('No se pudo actualizar'),content:SelectableText(e.toString()),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Entendido'))]));
		} finally {
			progreso.dispose(); etapa.dispose();
			if (mounted) setState(()=>_instalando=false);
		}
	}
	@override
	Widget build(BuildContext context) {
		if (_nuevas.isEmpty) return const SizedBox.shrink();
		return AnimatedBuilder(animation:_pulso,builder:(context,child){
			final t=Curves.easeInOut.transform(_pulso.value);
			return Container(decoration:BoxDecoration(shape:BoxShape.circle,boxShadow:[BoxShadow(color:context.primaryPurple.withValues(alpha:0.45*(1-t)),blurRadius:6+14*t,spreadRadius:1+5*t)]),child:child);
		},child:Badge(smallSize:10,backgroundColor:context.accentOrange,child:FloatingActionButton.small(heroTag:'btn_actualizar',tooltip:'Actualizaciones disponibles',backgroundColor:context.primaryPurple,foregroundColor:Colors.white,elevation:2,onPressed:_instalando?null:_alPresionar,child:const Icon(Icons.browser_updated))));
	}
}

class _DialogoProgreso extends StatelessWidget {
	final ValueNotifier<double?> progreso;
	final ValueNotifier<String> etapa;

	const _DialogoProgreso({required this.progreso, required this.etapa});

	@override
	Widget build(BuildContext context) {
		return AlertDialog(
			backgroundColor: context.surfaceWhite,
			surfaceTintColor: Colors.transparent,
			shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.radiusLg)),
			title: const Text('Actualizando Firma GERESA'),
			content: SizedBox(
				width: 380,
				child: AnimatedBuilder(
					animation: Listenable.merge([progreso, etapa]),
					builder: (context, _) {
						final valor = progreso.value;
						return Column(
							mainAxisSize: MainAxisSize.min,
							crossAxisAlignment: CrossAxisAlignment.start,
							children: [
								ClipRRect(
									borderRadius: BorderRadius.circular(context.radiusPill),
									child: LinearProgressIndicator(
										value: valor,
										minHeight: 8,
										color: context.primaryPurple,
										backgroundColor: context.surfaceGrey,
									),
								),
								const SizedBox(height: 12),
								Text(
									valor == null ? '${etapa.value}…' : '${etapa.value} ${(valor * 100).toStringAsFixed(0)} %',
									style: Theme.of(context).textTheme.titleSmall,
								),
								const SizedBox(height: 4),
								Text(
									'No cierres la aplicación. Se reiniciará sola al terminar.',
									style: Theme.of(context).textTheme.bodyMedium,
								),
							],
						);
					},
				),
			),
		);
	}
}
