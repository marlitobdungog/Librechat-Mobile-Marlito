import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/repositories/auth_repository.dart';
import 'data/services/token_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final auth = AuthRepository(store: SecureTokenStore())..restore();
  runApp(LibreChatApp(auth: auth));
}
