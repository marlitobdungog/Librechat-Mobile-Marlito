import 'package:material_ui/material_ui.dart';

import '../../data/repositories/auth_repository.dart';

/// Placeholder until the chat list lands.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.auth});

  final AuthRepository auth;

  @override
  Widget build(BuildContext context) {
    final user = auth.user;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chats'),
        actions: [
          IconButton(
            key: const Key('signOut'),
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: auth.signOut,
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Signed in as ${user?.displayName ?? ''}\n${auth.serverUrl?.host ?? ''}',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
