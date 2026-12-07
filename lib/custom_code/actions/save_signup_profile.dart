// Automatic FlutterFlow imports
import '/backend/backend.dart';
import '/backend/schema/structs/index.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/custom_code/actions/index.dart'; // Imports other custom actions
import '/flutter_flow/custom_functions.dart'; // Imports custom functions
import 'package:flutter/material.dart';
// Begin custom action code
// DO NOT REMOVE OR MODIFY THE CODE ABOVE!

import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import '/custom_code/onboarding_flow.dart' show deviceTimezone;

Future<String> saveSignupProfile(String? displayName, String? phone,
    String? country, String? regionCity, String? state) async {
  displayName ??= '';
  phone ??= '';
  country ??= '';
  regionCity ??= '';
  state ??= '';
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return 'no_user';
    await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
      'country': country.trim(),
      'city': regionCity.trim(),
      'regionCity': regionCity.trim(),
      'state': state.trim(),
      'locationUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    final token = await user.getIdToken();
    final p = phone.trim();
    final validPhone = RegExp(r'^[+()\-\s\d]{6,20}$').hasMatch(p) ? p : '';
    // The phone's time zone, so reminders arrive at local time without the
    // member typing it.
    final timezone = await deviceTimezone();
    // Fire-and-forget so sign-up navigates immediately; failures are harmless
    // (the profile can be completed later).
    unawaited(http
        .post(
          Uri.parse(
            'https://us-central1-kingdom-heirs-discipleshipapp.cloudfunctions.net/updateUserProfile',
          ),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'authToken': token,
            'displayName': displayName.trim(),
            'phone': validPhone,
            'country': country.trim(),
            'regionCity': regionCity.trim(),
            'city': regionCity.trim(),
            'state': state.trim(),
            if (timezone.isNotEmpty) 'timezone': timezone,
            if ((FFLocalizations.getStoredLocale()?.languageCode ?? '')
                .isNotEmpty)
              'preferredLanguage':
                  FFLocalizations.getStoredLocale()!.languageCode,
          }),
        )
        .timeout(const Duration(seconds: 20))
        .then((_) {}, onError: (_) {}));
    return 'saved';
  } catch (_) {
    return 'error';
  }
}

Future<bool> saveMemberLocation(
    String? country, String? city, String? state) async {
  final user = FirebaseAuth.instance.currentUser;
  final cleanCountry = (country ?? '').trim();
  final cleanCity = (city ?? '').trim();
  final cleanState = (state ?? '').trim();
  if (user == null ||
      cleanCountry.isEmpty ||
      cleanCity.isEmpty ||
      cleanState.isEmpty) {
    return false;
  }
  try {
    await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
      'country': cleanCountry,
      'city': cleanCity,
      'regionCity': cleanCity,
      'state': cleanState,
      'locationUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return true;
  } catch (error) {
    debugPrint('Saving member location failed: $error');
    return false;
  }
}
