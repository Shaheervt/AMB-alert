import 'package:amb_mobile/screens/admin/admin_home_screen.dart';
import 'package:amb_mobile/screens/ambulance_home_screen.dart';
import 'package:amb_mobile/screens/pending_approval_screen.dart';
import 'package:amb_mobile/screens/user_home_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class RoleRedirector extends StatelessWidget {
  const RoleRedirector({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      // This should ideally not be reached if the stream in main.dart is working correctly
      return const Center(child: Text('User not found.'));
    }

    return FutureBuilder<DocumentSnapshot>(
      future: FirebaseFirestore.instance.collection('users').doc(user.uid).get(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return const Center(child: Text('An error occurred.'));
        }

        if (!snapshot.hasData || !snapshot.data!.exists) {
          // Handle case where user document doesn't exist
          return const Center(child: Text('User data not found.'));
        }

        final data = snapshot.data!.data() as Map<String, dynamic>;
        final role = data['role'];
        final status = data['status'];

        switch (role) {
          case 'user':
            return const UserHomeScreen();
          case 'ambulance':
            if (status == 'approved') {
              return const AmbulanceHomeScreen();
            } else {
              return const PendingApprovalScreen();
            }
          case 'admin':
            return const AdminHomeScreen();
          default:
            // Default to user home screen if role is unknown
            return const UserHomeScreen();
        }
      },
    );
  }
}
