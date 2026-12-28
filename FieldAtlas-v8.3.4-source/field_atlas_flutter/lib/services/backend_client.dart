import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/survey_repository.dart';

const defaultBackendUrl = String.fromEnvironment('FIELDATLAS_BACKEND_URL');
const backendDeviceApiKey = String.fromEnvironment('FIELDATLAS_DEVICE_API_KEY');
const backendUrlLocked = bool.fromEnvironment(
  'FIELDATLAS_LOCK_BACKEND_URL',
  defaultValue: false,
);

class FieldAtlasBackendClient {
  static const _deviceKey = 'field_atlas_phone_device_id_v1';
  static const _licenseKey = 'field_atlas_backend_license_v1';
  static const _urlKey = 'field_atlas_backend_url_v1';

  Future<String?> backendBaseUrl() async {
    if (backendUrlLocked) {
      final value = defaultBackendUrl.trim();
      return value.isEmpty ? null : value.replaceFirst(RegExp(r'/+$'), '');
    }
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString(_urlKey)?.trim();
    final value = saved == null || saved.isEmpty ? defaultBackendUrl.trim() : saved;
    return value.isEmpty ? null : value.replaceFirst(RegExp(r'/+$'), '');
  }

  Future<bool> isConfigured() async => await backendBaseUrl() != null;

  Future<void> saveBackendUrl(String value) async {
    if (backendUrlLocked) {
      throw StateError('The backend URL is locked in this production APK.');
    }
    final normalized = value.trim().replaceFirst(RegExp(r'/+$'), '');
    if (!normalized.startsWith('http://') && !normalized.startsWith('https://')) {
      throw ArgumentError('Backend URL must start with http:// or https://');
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_urlKey, normalized);
  }

  Future<String?> storedLicense() async {
    final preferences = await SharedPreferences.getInstance();
    final value = preferences.getString(_licenseKey)?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  Future<String> phoneDeviceId() async {
    final preferences = await SharedPreferences.getInstance();
    final existing = preferences.getString(_deviceKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final random = Random.secure();
    final id = List<String>.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final generated = 'android-$id';
    await preferences.setString(_deviceKey, generated);
    return generated;
  }

  Future<String?> _licenseForRequest() async {
    final saved = await storedLicense();
    return saved ?? (backendDeviceApiKey.trim().isEmpty ? null : backendDeviceApiKey);
  }

  Future<String> activateLicense({required String licenseCode, String? esp32DeviceId}) async {
    if (!await isConfigured()) {
      throw StateError('Enter the backend URL before activating a license.');
    }
    final response = await _post('/api/v1/licenses/activate', {
      'license_code': licenseCode.trim(),
      'esp32_device_id': esp32DeviceId,
    });
    final phoneId = '${response['phone_device_id'] ?? ''}'.trim();
    if (phoneId.isEmpty) throw StateError('Backend returned no phone device ID.');
    final preferences = await SharedPreferences.getInstance();
    await preferences
      ..setString(_deviceKey, phoneId)
      ..setString(_licenseKey, licenseCode.trim());
    return phoneId;
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, Object?> payload, {String? apiKey}) async {
    final baseUrl = await backendBaseUrl();
    if (baseUrl == null) throw StateError('Backend URL is not configured.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.postUrl(Uri.parse('$baseUrl$path'));
      request.headers
        ..contentType = ContentType.json
        ..set('Accept', 'application/json');
      if (apiKey != null && apiKey.isNotEmpty) {
        request.headers.set('X-Device-Api-Key', apiKey);
      }
      request.write(jsonEncode(payload));
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final detail = decoded is Map ? decoded['detail'] : null;
        throw HttpException('$detail (HTTP ${response.statusCode})');
      }
      return Map<String, dynamic>.from(decoded as Map);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> sync(List<SurveySession> sessions, {String? esp32DeviceId}) async {
    if (!await isConfigured()) return;
    final license = await _licenseForRequest();
    if (license == null) return;
    await _post(
      '/api/v1/sync',
      {
        'phone_device_id': await phoneDeviceId(),
        'esp32_device_id': esp32DeviceId,
        'sessions': sessions.map((session) => session.toJson()).toList(),
      },
      apiKey: license,
    );
  }
}
