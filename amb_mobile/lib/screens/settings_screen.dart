import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
      ),
      body: ListView(
        children: [
          ListTile(
            title: const Text('App Settings'),
            leading: const Icon(Icons.settings_applications),
            onTap: () {
              // TODO: Navigate to app settings page
            },
          ),
          ListTile(
            title: const Text('Profile Settings'),
            leading: const Icon(Icons.person),
            onTap: () {
              // TODO: Navigate to profile settings page
            },
          ),
          const Divider(),
          ListTile(
            title: const Text('Logout'),
            leading: const Icon(Icons.logout),
            onTap: () async {
              await FirebaseAuth.instance.signOut();
              // The auth state listener in main.dart will handle navigation
            },
          ),
        ],
      ),
    );
  }
}
