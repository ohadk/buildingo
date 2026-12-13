import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'api_client.dart';
import 'models.dart';
import 'realtime.dart';

typedef ApiPatch =
    Future<Map<String, dynamic>> Function(
      String path,
      Map<String, dynamic> body,
    );

/// App-level session state layered on top of Firebase Auth: after OTP
/// sign-in it exchanges the ID token with the backend (which creates or
/// fetches the Supabase `users` row and consumes pending invitations),
/// then keeps the profile + building context in memory.
class SessionController extends ChangeNotifier {
  /// [patch] replaces the PATCH call in tests; the app uses the real API.
  SessionController({ApiPatch? patch}) : _patch = patch ?? api.patch;

  final ApiPatch _patch;

  AppUser? user;
  Building? building;
  Apartment? apartment;
  JoinRequest? joinRequest;
  double? monthlyFeePreview;

  /// Non-null when access is frozen:
  /// 'trial_expired' | 'blocked' | 'account_suspended'.
  String? blockedReason;

  /// Optional message for account_suspended (from admin status_reason).
  String? statusReason;
  bool loading = false;
  String? error;

  bool get signedIn => FirebaseAuth.instance.currentUser != null;

  /// Token exchange after OTP verification (or on app start when a
  /// Firebase user is already cached on the device).
  Future<void> bootstrap({String? inviteCode}) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final idToken = await FirebaseAuth.instance.currentUser!.getIdToken();
      await api.post('/api/auth/session', {
        'idToken': idToken,
        if (inviteCode != null && inviteCode.isNotEmpty)
          'inviteCode': inviteCode,
      });
      // Warm the public share origin (join links) from server config.
      await ApiClient.resolvePublicWebUrl();
      await refreshMe();
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> refreshMe() async {
    final data = await api.get('/api/auth/me');
    user = AppUser.fromJson(data['user']);
    building = data['building'] != null
        ? Building.fromJson(data['building'])
        : null;
    apartment = data['apartment'] != null
        ? Apartment.fromJson(data['apartment'])
        : null;
    joinRequest = data['joinRequest'] != null
        ? JoinRequest.fromJson(data['joinRequest'])
        : null;
    monthlyFeePreview = (data['monthlyFeePreview'] as num?)?.toDouble();
    blockedReason = data['blockedReason'] as String?;
    statusReason = data['statusReason'] as String? ?? user?.statusReason;
    await realtime.setBuilding(blockedReason == null ? building?.id : null);
    notifyListeners();
  }

  /// Vaad self-service: create a building and become its committee.
  /// Returns the WhatsApp-shareable join link.
  Future<String> createBuilding(Map<String, dynamic> body) async {
    final res = await api.post('/api/buildings/self-serve', body);
    await refreshMe();
    return res['joinLink'] as String;
  }

  /// Join by code — either a personal invite code or a building
  /// join link code shared by the Vaad. Building codes take the full
  /// tenant profile so the Vaad can review it.
  Future<void> joinWithCode(
    String code, {
    int? apartmentNumber,
    String? fullName,
    String? email,
    int? numOccupants,
    int? floor,
    List<String>? parkingSpots,
    String? docPath,
    String? arnonaDocPath,
    double? sizeSqm,
  }) async {
    await api.post('/api/join', {
      'code': code,
      'apartmentNumber': ?apartmentNumber,
      if (fullName != null && fullName.isNotEmpty) 'fullName': fullName,
      if (email != null && email.isNotEmpty) 'email': email,
      'numOccupants': ?numOccupants,
      'floor': ?floor,
      if (parkingSpots != null && parkingSpots.isNotEmpty)
        'parkingSpots': parkingSpots,
      'docPath': ?docPath,
      'arnonaDocPath': ?arnonaDocPath,
      'sizeSqm': ?sizeSqm,
    });
    await refreshMe();
  }

  /// Tenant asks to join a building found by address; Vaad approves
  /// after reviewing the full profile.
  Future<void> requestJoin({
    required String buildingId,
    required int apartmentNumber,
    required String fullName,
    String? email,
    int? numOccupants,
    int? floor,
    List<String>? parkingSpots,
    String? docPath,
    String? arnonaDocPath,
    double? sizeSqm,
  }) async {
    await api.post('/api/join-requests', {
      'buildingId': buildingId,
      'apartmentNumber': apartmentNumber,
      'fullName': fullName,
      if (email != null && email.isNotEmpty) 'email': email,
      'numOccupants': ?numOccupants,
      'floor': ?floor,
      if (parkingSpots != null && parkingSpots.isNotEmpty)
        'parkingSpots': parkingSpots,
      'docPath': ?docPath,
      'arnonaDocPath': ?arnonaDocPath,
      'sizeSqm': ?sizeSqm,
    });
    await refreshMe();
  }

  Future<void> completeOnboarding({
    required String fullName,
    required int numOccupants,
    String? email,
  }) async {
    await api.post('/api/onboarding', {
      'fullName': fullName,
      'numOccupants': numOccupants,
      if (email != null && email.isNotEmpty) 'email': email,
    });
    await refreshMe();
  }

  /// Self-service profile edit (name / email / occupants).
  Future<void> updateProfile({
    String? fullName,
    String? email,
    int? numOccupants,
  }) async {
    await api.patch('/api/auth/me', {
      if (fullName != null && fullName.isNotEmpty) 'fullName': fullName,
      // Empty string clears the stored email.
      if (email != null) 'email': email.isEmpty ? null : email,
      'numOccupants': ?numOccupants,
    });
    await refreshMe();
  }

  /// Opt in to (or out of) WhatsApp copies of notifications. The choice is
  /// stored on the server, which is what decides who gets a message.
  Future<void> setWhatsappNotifications(bool enabled) async {
    final res = await _patch('/api/auth/me', {
      'whatsappNotifications': enabled,
    });
    // The save answers with the saved profile. Asking the server again would
    // add a request that can fail on its own — and then a choice the server
    // did record would look unsaved here.
    user = AppUser.fromJson(res['user'] as Map<String, dynamic>);
    notifyListeners();
  }

  /// Uploads a new profile picture and refreshes the signed URL.
  Future<void> uploadAvatar(List<int> bytes, String filename) async {
    await api.uploadFile('/api/profile/avatar', bytes: bytes, filename: filename);
    await refreshMe();
  }

  Future<void> signOut() async {
    await FirebaseAuth.instance.signOut();
    await realtime.setBuilding(null);
    user = null;
    building = null;
    apartment = null;
    joinRequest = null;
    blockedReason = null;
    statusReason = null;
    notifyListeners();
  }

  /// Soft-deletes the account on the server, then clears local auth.
  Future<void> deleteAccount() async {
    await api.delete('/api/account');
    await signOut();
  }
}
