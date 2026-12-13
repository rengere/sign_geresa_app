import 'package:window_manager/window_manager.dart';

class WindowConfig {
	WindowConfig._();

	static Future<void> inicializar() async {
		// Conservar las dimensiones iniciales definidas por el runner.
		final tamanoInicial = await windowManager.getSize();

		// Limitar la reducción sin impedir ampliar o maximizar la ventana.
		await windowManager.setMinimumSize(tamanoInicial);
	}
}
