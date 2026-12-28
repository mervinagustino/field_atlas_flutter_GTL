// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'models/depth_calibration.dart';
import 'models/survey_repository.dart';
import 'models/telemetry.dart';
import 'services/backend_client.dart';
import 'services/spp_client.dart';
import 'widgets/field_painters.dart';

const _background = Color(0xFF0B1516);
const _panel = Color(0xFF142324);
const _teal = Color(0xFF42D6C3);
const _copper = Color(0xFFE39A62);

const _profiles = <({String name, String category, Color color})>[
  (name: 'Gold', category: 'NON-FERROUS', color: Color(0xFFFFD700)),
  (name: 'Silver', category: 'NON-FERROUS', color: Color(0xFFE0E6ED)),
  (name: 'Brass / Bronze', category: 'NON-FERROUS', color: Color(0xFFCD7F32)),
  (name: 'Copper', category: 'NON-FERROUS', color: Color(0xFFE87A3E)),
  (name: 'Platinum', category: 'NON-FERROUS', color: Color(0xFFA8DADC)),
  (name: 'Rhodium', category: 'NON-FERROUS', color: Color(0xFFC77DFF)),
  (name: 'Palladium', category: 'NON-FERROUS', color: Color(0xFF72EFDD)),
  (name: 'Iron', category: 'FERROUS', color: Color(0xFFFF3B30)),
  (name: 'Steel', category: 'FERROUS', color: Color(0xFFFF7A00)),
  (name: 'Nickel', category: 'FERROUS', color: Color(0xFFFFBE0B)),
  (name: 'Chromium', category: 'FERROUS', color: Color(0xFF4CC9F0)),
  (name: 'Sand dry', category: 'GROUND', color: Color(0xFFF4A261)),
  (name: 'Soil moist', category: 'GROUND', color: Color(0xFF2EC4B6)),
  (name: 'Void: water test', category: 'VOID TEST', color: Color(0xFF00B4D8)),
  (name: 'Void: air test', category: 'VOID TEST', color: Color(0xFFF1FAEE)),
  (name: 'Void: filled test', category: 'VOID TEST', color: Color(0xFFB5179E)),
  (
    name: 'Mineral rock sample · manual label',
    category: 'GEOLOGY ANNOTATION',
    color: Color(0xFF8D6E63),
  ),
  (
    name: 'Mineralized soil sample · manual label',
    category: 'GEOLOGY ANNOTATION',
    color: Color(0xFF9CCC65),
  ),
];

void main() => runApp(const FieldAtlasApp());

class FieldAtlasApp extends StatelessWidget {
  const FieldAtlasApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Field Atlas',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: _background,
      colorScheme: ColorScheme.fromSeed(
        seedColor: _teal,
        brightness: Brightness.dark,
      ),
      sliderTheme: const SliderThemeData(
        showValueIndicator: ShowValueIndicator.onDrag,
      ),
    ),
    home: const ScannerHome(),
  );
}

class ScannerHome extends StatefulWidget {
  const ScannerHome({super.key});
  @override
  State<ScannerHome> createState() => _ScannerHomeState();
}

class _ScannerHomeState extends State<ScannerHome> {
  final _client = SppClient();
  final _backend = FieldAtlasBackendClient();
  final _repository = SurveyRepository();
  final _depthCalibrationRepository = DepthCalibrationRepository();
  final _knownDepthController = TextEditingController();
  final _gridKey = GlobalKey();
  final List<double> _signalHistory = [];
  final List<double> _grid = List<double>.filled(64, 0);
  final List<double?> _rxGrid = List<double?>.filled(64, null);
  final List<double?> _magGridNT = List<double?>.filled(64, null);
  final List<bool> _occupied = List<bool>.filled(64, false);
  final List<bool> _positiveHits = List<bool>.filled(64, false);
  final List<Color?> _cellColors = List<Color?>.filled(64, null);
  double _surfaceRotationX = 0.72, _surfaceRotationY = -0.62;
  double _surfaceYawDegrees = 324.5;
  double _surfacePitchDegrees = 41.3;
  double _surfaceZoom = 1, _surfaceZoomStart = 1, _surfaceLastTwist = 0;
  final List<SurveySession> _sessions = [];
  final List<DepthCalibrationSample> _depthCalibrationSamples = [];
  StreamSubscription<ScannerTelemetry>? _telemetrySubscription;
  Timer? _settingsSyncTimer;
  List<Map<String, String>> _paired = [];
  ScannerTelemetry? _state;
  int _tab = 0, _selectedCell = 0;
  int? _lastMarkEventCounter;
  String? _markEventDeviceId;
  Future<void> _physicalMarkQueue = Future<void>.value();
  int _cellProfileChoice = -1;
  int _surveyLayerFilter = 0;
  int _surveyDataLayer = 0;
  int _surveyPalette = 0;
  int _surveyDepthBand = -1;
  double _surveyMinimumResponse = 0;
  String? _selectedAddress, _activeSessionId, _displaySessionId;
  DateTime? _lastTelemetryAt;
  String _connectionLabel =
      'Pair the ESP32 in Android Bluetooth settings first';
  double _gain = 1;
  int _adsPga = 1;
  int _threshold = 60;
  double _txDuty = 10, _txFrequency = 10000, _magThreshold = .025;
  bool _busy = false, _surface = false, _settingsEditing = false;
  bool _surveyShowContours = false;
  bool _surveyHighlightSharpPeaks = false;
  bool _surveyMoistureLabelsOnly = false;
  bool _surveySideBySide = true;
  bool _depthCalibrationLoading = true;
  int _manualMagDepthProfileId = 0;
  String _displayView = 'WAVE';

  bool get _connected => _client.isConnected;
  Color get _profileColor {
    final parsed = int.tryParse(
      (_state?.profileColor ?? '').replaceFirst('#', ''),
      radix: 16,
    );
    return parsed == null ? _teal : Color(0xFF000000 | parsed);
  }

  int? get _livePreviewValue {
    final session = _activeSession;
    final state = _state;
    if (!_connected ||
        session == null ||
        state == null ||
        state.scanMode != session.scanMode) {
      return null;
    }
    if (session.scanMode == 'MANUAL_MAG') {
      if (!state.manualScanActive ||
          !state.magBaselineValid ||
          state.magDeltaG == null) {
        return null;
      }
    } else if (!state.txEnabled ||
        !state.receiverBaselineValid ||
        !state.rxReadingValid ||
        state.rxExcessMv == null) {
      return null;
    }
    return state.signalPct ?? state.anomalyPct;
  }

  Color? get _livePreviewProfileColor {
    final state = _state;
    if (state == null || _cellProfileChoice == -3) return null;
    if (_cellProfileChoice >= 0 && _cellProfileChoice < _profiles.length) {
      return _profiles[_cellProfileChoice].color;
    }
    if (_cellProfileChoice == -2) {
      final id = state.scanMode == 'MANUAL_MAG'
          ? null
          : state.classifiedProfileId;
      return id != null && id >= 0 && id < _profiles.length
          ? _profiles[id].color
          : null;
    }
    if (state.scanMode == 'MANUAL_MAG') return const Color(0xFF2EC4B6);
    final id = state.profileId;
    return id >= 0 && id < _profiles.length
        ? _profiles[id].color
        : _profileColor;
  }

  Color _colorForHex(String hex, {Color fallback = _teal}) {
    final parsed = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
    if (parsed == null) return fallback;
    return Color(parsed > 0xFFFFFF ? parsed : 0xFF000000 | parsed);
  }

  String _hexForColor(Color color) =>
      '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}';

  SurveySession? get _activeSession {
    for (final session in _sessions) {
      if (session.id == _activeSessionId) return session;
    }
    return null;
  }

  SurveySession? get _displaySession {
    final id = _activeSessionId ?? _displaySessionId;
    for (final session in _sessions) {
      if (session.id == id) return session;
    }
    return null;
  }

  List<String?> get _profileLabelGrid {
    final labels = List<String?>.filled(64, null);
    for (final point in _displaySession?.points ?? const <SurveyPoint>[]) {
      if (point.cell >= 1 && point.cell <= 64) {
        labels[point.cell - 1] = point.profile;
      }
    }
    return labels;
  }

  double? _depthEstimateForPoint(SurveyPoint point) {
    if (!point.targetLocked ||
        point.depthProfileId == null ||
        point.depthConfigurationKey == null) {
      return null;
    }
    final double? featureValue;
    if (point.scanMode == 'STANDARD') {
      final value = point.rxExcessMv;
      featureValue = value == null || !value.isFinite ? null : value.abs();
    } else if (point.scanMode == 'MANUAL_MAG') {
      final value =
          point.magDeltaNT ??
          (point.magDeltaG == null ? null : point.magDeltaG! * 100000);
      featureValue = value == null || !value.isFinite ? null : value.abs();
    } else {
      return null;
    }
    if (featureValue == null) return null;
    return DepthCalibrationModel.estimate(
      samples: _depthCalibrationSamples,
      profileId: point.depthProfileId!,
      scanMode: point.scanMode,
      configurationKey: point.depthConfigurationKey!,
      featureValue: featureValue,
    )?.depthMeters;
  }

  List<double?> get _surveyDepthValues {
    final depths = List<double?>.filled(64, null);
    for (final point in _displaySession?.points ?? const <SurveyPoint>[]) {
      if (point.cell < 1 || point.cell > 64) continue;
      depths[point.cell - 1] = _depthEstimateForPoint(point);
    }
    return depths;
  }

  List<double> get _validSurveyDepths => _surveyDepthValues
      .whereType<double>()
      .where((depth) => depth.isFinite)
      .toList();

  String _surveyDepthBandLabel(int band) {
    final depths = _validSurveyDepths;
    if (depths.isEmpty) return 'No locked in-range depth estimates';
    final minimum = depths.reduce((a, b) => math.min(a, b).toDouble());
    final maximum = depths.reduce((a, b) => math.max(a, b).toDouble());
    final span = maximum - minimum;
    final lower = minimum + span * band / 10;
    final upper = minimum + span * (band + 1) / 10;
    return 'Band ${band + 1}/10 · ${lower.toStringAsFixed(2)}–${upper.toStringAsFixed(2)} m';
  }

  int get _effectiveSurveyDataLayer {
    final scanMode = _displaySession?.scanMode ?? _state?.scanMode;
    return scanMode == 'MANUAL_MAG' && _surveyDataLayer == 1
        ? 0
        : _surveyDataLayer;
  }

  @override
  void initState() {
    super.initState();
    _telemetrySubscription = _client.telemetry.listen(
      _onTelemetry,
      onError: (Object e) {
        if (mounted) setState(() => _connectionLabel = 'SPP read error: $e');
      },
    );
    _restoreSessions();
    _restoreDepthCalibration();
  }

  Future<void> _restoreSessions() async {
    final loaded = await _repository.load();
    if (!mounted) return;
    setState(() => _sessions.addAll(loaded));
    unawaited(_syncSessions(loaded));
  }

  Future<void> _restoreDepthCalibration() async {
    final loaded = await _depthCalibrationRepository.load();
    if (!mounted) return;
    setState(() {
      _depthCalibrationSamples
        ..clear()
        ..addAll(loaded);
      _depthCalibrationLoading = false;
    });
  }

  String _depthConfigurationKey(ScannerTelemetry state) {
    if (state.scanMode == 'MANUAL_MAG') {
      return 'MANUAL_MAG|${state.magSensor.toUpperCase()}';
    }
    return 'STANDARD|${state.rxAdcSource.toUpperCase()}|${state.frequencyHz}|${state.dutyPct}|${state.digitalGain.toStringAsFixed(3)}|PGA${state.ads1256Pga}';
  }

  double? _depthFeatureValue(ScannerTelemetry state) {
    if (state.scanMode == 'MANUAL_MAG') {
      if (!state.manualScanActive || !state.magBaselineValid) return null;
      final value =
          state.magDeltaNT ??
          (state.magDeltaG == null ? null : state.magDeltaG! * 100000);
      return value == null || !value.isFinite ? null : value.abs();
    }
    if (state.scanMode != 'STANDARD' ||
        !state.txEnabled ||
        !state.receiverBaselineValid ||
        !state.rxReadingValid ||
        state.rxExcessMv == null ||
        !state.rxExcessMv!.isFinite) {
      return null;
    }
    return state.rxExcessMv!.abs();
  }

  int? _depthProfileId(ScannerTelemetry state) {
    final profileId = state.scanMode == 'MANUAL_MAG'
        ? _manualMagDepthProfileId
        : state.profileId;
    return profileId >= 0 && profileId < 11 ? profileId : null;
  }

  List<DepthCalibrationSample> _matchingDepthSamples(ScannerTelemetry state) {
    final profileId = _depthProfileId(state);
    if (profileId == null) return const [];
    return DepthCalibrationModel.matchingSamples(
      samples: _depthCalibrationSamples,
      profileId: profileId,
      scanMode: state.scanMode,
      configurationKey: _depthConfigurationKey(state),
    );
  }

  bool get _hasFreshTelemetry {
    final lastTelemetryAt = _lastTelemetryAt;
    if (!_connected || lastTelemetryAt == null) return false;
    final age = DateTime.now().difference(lastTelemetryAt);
    return !age.isNegative && age <= const Duration(seconds: 2);
  }

  DepthEstimate? get _liveDepthEstimate {
    final state = _state;
    if (state == null || !_hasFreshTelemetry || !state.targetLocked) {
      return null;
    }
    final profileId = _depthProfileId(state);
    final featureValue = _depthFeatureValue(state);
    if (profileId == null || featureValue == null) return null;
    return DepthCalibrationModel.estimate(
      samples: _depthCalibrationSamples,
      profileId: profileId,
      scanMode: state.scanMode,
      configurationKey: _depthConfigurationKey(state),
      featureValue: featureValue,
    );
  }

  String get _liveDepthStatus {
    final state = _state;
    if (!_connected || state == null) {
      return 'Calibrated depth estimate: unavailable · connect to the scanner.';
    }
    if (!_hasFreshTelemetry) {
      return 'Calibrated depth estimate: waiting for fresh scanner telemetry.';
    }
    if (!state.targetLocked) {
      return 'Calibrated depth estimate: waiting for a stable TARGET LOCK.';
    }
    final profileId = _depthProfileId(state);
    if (profileId == null) {
      return 'Calibrated depth estimate: select a supported metal profile.';
    }
    final featureValue = _depthFeatureValue(state);
    if (featureValue == null) {
      return 'Calibrated depth estimate: current sensor reading or baseline is unavailable.';
    }
    final points = _matchingDepthSamples(state);
    if (points.length < 2) {
      return 'Calibrated depth estimate: add at least 2 known-depth reference points for ${_profiles[profileId].name} in Settings.';
    }
    final estimate = _liveDepthEstimate;
    if (estimate == null) {
      return 'Calibrated depth estimate: no result; reading is outside the calibration range or the reference curve is inconsistent.';
    }
    return 'Experimental calibrated depth: ${estimate.depthMeters.toStringAsFixed(2)} m · ${estimate.referenceCount} references · same target/setup only.';
  }

  bool get _canCaptureDepthReference {
    final state = _state;
    final depth = double.tryParse(_knownDepthController.text.trim());
    return !_depthCalibrationLoading &&
        _hasFreshTelemetry &&
        state != null &&
        state.targetLocked &&
        _depthProfileId(state) != null &&
        (_depthFeatureValue(state) ?? 0) > 0 &&
        depth != null &&
        depth.isFinite &&
        depth >= 0;
  }

  Future<void> _captureDepthReference() async {
    final state = _state;
    final depth = double.tryParse(_knownDepthController.text.trim());
    final profileId = state == null ? null : _depthProfileId(state);
    final featureValue = state == null ? null : _depthFeatureValue(state);
    if (!_canCaptureDepthReference ||
        state == null ||
        depth == null ||
        profileId == null ||
        featureValue == null) {
      _snack(
        'Need fresh telemetry, a valid baseline, TARGET LOCK, a metal profile, and a known depth in metres.',
      );
      return;
    }
    final configurationKey = _depthConfigurationKey(state);
    final existing = DepthCalibrationModel.matchingSamples(
      samples: _depthCalibrationSamples,
      profileId: profileId,
      scanMode: state.scanMode,
      configurationKey: configurationKey,
    );
    if (existing.any(
      (sample) => (sample.featureValue - featureValue).abs() < 1e-9,
    )) {
      _snack(
        'This sensor reading already exists for this profile/setup. Capture at a different known depth and response.',
      );
      return;
    }
    final sample = DepthCalibrationSample(
      profileId: profileId,
      profileName: _profiles[profileId].name,
      scanMode: state.scanMode,
      configurationKey: configurationKey,
      featureName: state.scanMode == 'MANUAL_MAG' ? '|ΔnT|' : '|RX excess mV|',
      featureValue: featureValue,
      depthMeters: depth,
      capturedAt: DateTime.now(),
    );
    final updated = [..._depthCalibrationSamples, sample];
    try {
      await _depthCalibrationRepository.save(updated);
      if (!mounted) return;
      setState(() {
        _depthCalibrationSamples
          ..clear()
          ..addAll(updated);
        _knownDepthController.clear();
      });
      _snack(
        'Saved a reference point for ${_profiles[profileId].name}. At least two consistent points are needed for an in-range estimate.',
      );
    } catch (error) {
      _snack('Could not save depth calibration: $error');
    }
  }

  Future<void> _removeDepthReference(DepthCalibrationSample sample) async {
    final updated = _depthCalibrationSamples
        .where((item) => item != sample)
        .toList();
    try {
      await _depthCalibrationRepository.save(updated);
      if (!mounted) return;
      setState(() {
        _depthCalibrationSamples
          ..clear()
          ..addAll(updated);
      });
    } catch (error) {
      _snack('Could not remove depth reference: $error');
    }
  }

  void _onTelemetry(ScannerTelemetry next) {
    if (!mounted) return;
    final signal = next.signalPct ?? next.anomalyPct;
    final previousState = _state;
    var pendingMarks = 0;
    final counter = next.markEventCounter;
    if (counter == null) {
      _lastMarkEventCounter = null;
      _markEventDeviceId = next.deviceId;
    } else if (_activeSession == null ||
        _lastMarkEventCounter == null ||
        _markEventDeviceId != next.deviceId ||
        (previousState != null && next.sequence < previousState.sequence)) {
      _lastMarkEventCounter = counter;
      _markEventDeviceId = next.deviceId;
    } else {
      final delta = (counter - _lastMarkEventCounter!) & 0xFFFFFFFF;
      _lastMarkEventCounter = counter;
      if (delta <= 32) {
        pendingMarks = delta;
      }
    }
    setState(() {
      _state = next;
      _displayView = next.displayView;
      _lastTelemetryAt = DateTime.now();
      if (!_settingsEditing) {
        _gain = next.digitalGain.clamp(.25, 8).toDouble();
        _adsPga = const {1, 2, 4, 8, 16, 32, 64}.contains(next.ads1256Pga)
            ? next.ads1256Pga
            : 1;
        _threshold = next.thresholdMv.clamp(1, 3000).toInt();
        _txDuty = next.dutyPct.clamp(1, 25).toDouble();
        _txFrequency = next.frequencyHz.clamp(500, 50000).toDouble();
        if (next.magThresholdG != null) {
          _magThreshold = next.magThresholdG!.clamp(.0005, 2.0).toDouble();
        }
      }
      if (signal != null) {
        _signalHistory.add(signal.toDouble().clamp(0, 100).toDouble());
        if (_signalHistory.length > 100) _signalHistory.removeAt(0);
      }
      _connectionLabel = 'Connected · ${next.firmwareVersion}';
    });
    if (previousState != null &&
        !previousState.targetHit &&
        next.targetHit &&
        !next.targetLocked) {
      _snack(
        'Unstable response hit — hold the scanner steady and center the response to establish target lock.',
      );
    } else if (previousState != null &&
        !previousState.targetLocked &&
        next.targetLocked) {
      _snack(
        'Target lock — response stayed within the hit state across consecutive readings.',
      );
    } else if (previousState?.targetLocked == true && !next.targetLocked) {
      _snack('Target lock released — response was no longer stable.');
    }
    if (pendingMarks > 0) _enqueuePhysicalMarks(pendingMarks);
  }

  void _beginSettingsEdit() {
    _settingsSyncTimer?.cancel();
    _settingsEditing = true;
  }

  void _resumeSettingsSyncSoon() {
    _settingsSyncTimer?.cancel();
    _settingsSyncTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _settingsEditing = false);
    });
  }

  void _enqueuePhysicalMarks(int count) {
    _physicalMarkQueue = _physicalMarkQueue
        .then((_) async {
          for (var i = 0; i < count; i++) {
            if (!mounted || _activeSession == null) break;
            await _markSample();
          }
        })
        .catchError((Object error) {
          if (mounted) _snack('Physical MARK failed: $error');
        });
  }

  Future<void> _chooseDisplayView(String view) async {
    if (!_connected || view == _displayView) return;
    final previous = _displayView;
    setState(() => _displayView = view);
    try {
      await _client.setDisplayView(view);
    } catch (error) {
      if (!mounted) return;
      setState(() => _displayView = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Display mode was not changed: $error')),
      );
    }
  }

  Future<void> _loadPairedDevices() async {
    setState(() {
      _busy = true;
      _connectionLabel = 'Requesting Android Bluetooth permission…';
    });
    try {
      final devices = await _client.pairedDevices();
      if (!mounted) return;
      setState(() {
        _paired = devices;
        _connectionLabel = devices.isEmpty
            ? 'Pair FieldAtlas-v8 in Android Bluetooth settings, then reload'
            : 'Select the paired Devic scanner';
        _selectedAddress = null;
      });
    } catch (error) {
      if (mounted) setState(() => _connectionLabel = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect(String address) async {
    final matches = _paired.where((d) => d['address'] == address);
    final device = matches.isEmpty ? <String, String>{} : matches.first;
    setState(() {
      _busy = true;
      _connectionLabel = 'Connecting over Bluetooth SPP…';
    });
    try {
      final ok = await _client.connect(address);
      if (!ok) {
        throw StateError(
          'Could not connect. Confirm the scanner is powered and paired.',
        );
      }
      if (!mounted) return;
      setState(() {
        _selectedAddress = address;
        _connectionLabel = 'Connected · ${device['name'] ?? address}';
      });
      await _client.ping();
      if (_activeSession != null && _state?.markEventCounter != null) {
        await _client.armSurveyMark();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _selectedAddress = null;
          _connectionLabel = error.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _activateBackendLicense() async {
    if (!_connected || _state == null) {
      _snack('Connect to the ESP32 over Bluetooth before activating a license.');
      return;
    }
    final urlController = TextEditingController(
      text: await _backend.backendBaseUrl() ?? 'http://192.168.1.100:8000',
    );
    final licenseController = TextEditingController();
    final values = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Connect backend license'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!backendUrlLocked) ...[
              TextField(
                controller: urlController,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Backend URL',
                  hintText: 'http://192.168.1.100:8000',
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: licenseController,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'License code',
                hintText: 'Paste the code generated by the backend',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, [urlController.text, licenseController.text]),
            child: const Text('ACTIVATE'),
          ),
        ],
      ),
    );
    urlController.dispose();
    licenseController.dispose();
    if (values == null || values.length != 2 || values[1].trim().isEmpty) return;
    try {
      if (!backendUrlLocked) await _backend.saveBackendUrl(values[0]);
      final phoneId = await _backend.activateLicense(
        licenseCode: values[1],
        esp32DeviceId: _state!.deviceId,
      );
      _snack('License activated. Phone device ID: $phoneId');
      await _syncSessions(_sessions);
    } catch (error) {
      _snack('License activation failed: $error');
    }
  }

  Future<void> _disconnect() async {
    if (_connected) {
      try {
        await _client.disarmSurveyMark();
      } catch (_) {}
    }
    _lastMarkEventCounter = null;
    if (_state?.scanMode == 'MANUAL_MAG' && _state?.manualScanActive == true) {
      try {
        await _client.stopManualScan();
      } catch (_) {
        // Disconnect still proceeds; manual mode never energizes the TX stage.
      }
    }
    await _client.disconnect();
    if (mounted) {
      setState(() {
        _connectionLabel = 'Disconnected';
        _selectedAddress = null;
        _state = null;
        _lastTelemetryAt = null;
      });
    }
  }

  Future<void> _startSession() async {
    final state = _state;
    if (!_connected || state == null) {
      _snack('Connect to the ESP32 and wait for telemetry before starting.');
      return;
    }
    if (state.scanMode == 'STANDARD') {
      if (!state.txEnabled) {
        _snack('STANDARD survey requires TX enabled on the scanner.');
        return;
      }
      if (!state.receiverBaselineValid ||
          !state.rxReadingValid ||
          state.rxExcessMv == null) {
        _snack(
          'STANDARD survey requires a valid RX baseline and live ADC sample. Ground-balance with TX on first.',
        );
        return;
      }
    } else if (state.scanMode == 'MANUAL_MAG') {
      if (state.magSensor.toLowerCase() == 'none' || !state.magBaselineValid) {
        _snack(
          'A detected RM3100/MMC5983MA and a valid magnetic baseline are required.',
        );
        return;
      }
    } else {
      _snack('This firmware supports STANDARD and MANUAL MAG only.');
      return;
    }

    final controller = TextEditingController(
      text: 'Survey ${DateTime.now().toLocal().toString().substring(0, 16)}',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Start ${state.scanMode == 'STANDARD' ? 'standard TX/RX' : 'manual magnetometer'} survey',
        ),
        content: TextField(
          controller: controller,
          maxLength: 48,
          decoration: const InputDecoration(labelText: 'Session name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('START'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty) return;
    final latestState = _state;
    if (latestState == null || latestState.scanMode != state.scanMode) {
      _snack(
        'Scanner mode changed while the session dialog was open. Try again.',
      );
      return;
    }
    if (latestState.scanMode == 'STANDARD' &&
        (!latestState.txEnabled ||
            !latestState.receiverBaselineValid ||
            !latestState.rxReadingValid ||
            latestState.rxExcessMv == null)) {
      _snack(
        'STANDARD readiness changed. TX, RX baseline, and a fresh ADC sample are required.',
      );
      return;
    }
    if (latestState.scanMode == 'MANUAL_MAG' &&
        (latestState.magSensor.toLowerCase() == 'none' ||
            !latestState.magBaselineValid)) {
      _snack(
        'Magnetometer readiness changed. Re-check the sensor and baseline.',
      );
      return;
    }
    var scannerStarted = false;
    if (latestState.scanMode == 'MANUAL_MAG' ||
        latestState.supportsV82Settings) {
      try {
        await _client.startSurveyScan();
        scannerStarted = true;
      } catch (error) {
        _snack('$error');
        return;
      }
    }
    if (latestState.markEventCounter != null) {
      try {
        await _client.armSurveyMark();
      } catch (error) {
        _snack('Could not arm the ESP32 MARK button: $error');
        if (scannerStarted) {
          try {
            await _client.stopSurveyScan();
          } catch (_) {}
        }
        return;
      }
    }
    final session = SurveySession(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      startedAt: DateTime.now(),
      scanMode: state.scanMode,
    );
    setState(() {
      _sessions.insert(0, session);
      _activeSessionId = session.id;
      _displaySessionId = session.id;
      _lastMarkEventCounter = latestState.markEventCounter;
      _markEventDeviceId = latestState.deviceId;
      _cellProfileChoice = -1;
      _grid.fillRange(0, 64, 0);
      _rxGrid.fillRange(0, 64, null);
      _magGridNT.fillRange(0, 64, null);
      _occupied.fillRange(0, 64, false);
      _positiveHits.fillRange(0, 64, false);
      _cellColors.fillRange(0, 64, null);
      _selectedCell = 0;
    });
    await _persistSessions();
  }

  Future<void> _stopSession() async {
    if (_connected) {
      try {
        await _client.disarmSurveyMark();
      } catch (error) {
        _snack('$error');
      }
    }
    if (_connected &&
        (_state?.supportsV82Settings == true ||
            _activeSession?.scanMode == 'MANUAL_MAG')) {
      try {
        await _client.stopSurveyScan();
      } catch (error) {
        _snack('$error');
      }
    }
    setState(() => _activeSessionId = null);
    await _persistSessions();
  }

  Future<void> _markSample() async {
    final state = _state;
    final session = _activeSession;
    if (!_connected || state == null || session == null) {
      _snack('Start a survey session before marking a reading.');
      return;
    }
    if (_lastTelemetryAt == null ||
        DateTime.now().difference(_lastTelemetryAt!) >
            const Duration(seconds: 2)) {
      _snack(
        'No fresh scanner telemetry. Reconnect and wait for a live reading before marking.',
      );
      return;
    }
    if (state.supportsV82Settings && !state.scanActive) {
      _snack('The ESP32 scan is stopped. Start the scan again before marking.');
      return;
    }
    if (state.scanMode != session.scanMode) {
      _snack(
        'The scanner mode changed. Set the session mode again before marking.',
      );
      return;
    }

    final isManual = session.scanMode == 'MANUAL_MAG';
    if (isManual) {
      if (!state.manualScanActive ||
          !state.magBaselineValid ||
          state.magDeltaG == null) {
        _snack(
          'Wait for an active MANUAL MAG scan with a valid magnetometer sample.',
        );
        return;
      }
    } else if (!state.txEnabled ||
        !state.receiverBaselineValid ||
        !state.rxReadingValid ||
        state.rxExcessMv == null) {
      _snack(
        'STANDARD capture needs TX on, a valid receiver baseline, and a fresh ADC reading.',
      );
      return;
    }

    final reading = state.signalPct ?? state.anomalyPct;
    if (reading == null) {
      _snack('No valid response percentage is available yet.');
      return;
    }
    final int? assignedProfileId;
    final String labelSource;
    if (_cellProfileChoice == -3) {
      assignedProfileId = null;
      labelSource = 'UNLABELED';
    } else if (_cellProfileChoice == -2) {
      final candidate = isManual ? null : state.classifiedProfileId;
      assignedProfileId =
          candidate != null && candidate >= 0 && candidate < _profiles.length
          ? candidate
          : null;
      labelSource = assignedProfileId == null
          ? 'LIVE_MATCH_NONE'
          : 'LIVE_CLASSIFIER';
    } else if (_cellProfileChoice >= 0) {
      assignedProfileId = _cellProfileChoice;
      labelSource = 'MANUAL_LABEL';
    } else if (isManual) {
      assignedProfileId = null;
      labelSource = 'MAGNETOMETER_ONLY';
    } else {
      assignedProfileId =
          state.profileId >= 0 && state.profileId < _profiles.length
          ? state.profileId
          : null;
      labelSource = 'SCANNER_PROFILE';
    }
    final assignedProfile = assignedProfileId == null
        ? null
        : _profiles[assignedProfileId];
    final profile =
        assignedProfile?.name ?? (isManual ? 'MAG-ONLY' : 'UNLABELED');
    final category =
        assignedProfile?.category ??
        (isManual ? 'MAGNETOMETER ONLY' : state.mode);
    final sampleColor =
        assignedProfile?.color ?? (isManual ? const Color(0xFF2EC4B6) : _teal);
    final point = SurveyPoint(
      cell: _selectedCell + 1,
      value: reading,
      profile: profile,
      sensor: state.magSensor,
      scanMode: session.scanMode,
      category: category,
      colorHex: _hexForColor(sampleColor),
      profileId: assignedProfileId,
      labelSource: labelSource,
      targetHit: state.targetHit,
      targetLocked: state.targetLocked,
      depthProfileId: _depthProfileId(state),
      depthConfigurationKey: _depthConfigurationKey(state),
      rxAdcSource: isManual ? 'N/A' : state.rxAdcSource,
      rxEnvelopeMv: isManual ? null : state.rxEnvelopeMv,
      rxExcessMv: isManual ? null : state.rxExcessMv,
      txEnabled: isManual ? false : state.txEnabled,
      txFrequencyHz: isManual ? null : state.frequencyHz,
      txDutyPct: isManual ? null : state.dutyPct,
      similarityPct: labelSource == 'LIVE_CLASSIFIER'
          ? state.similarityPct
          : null,
      magDeltaG: state.magDeltaG,
      magDeltaNT:
          state.magDeltaNT ??
          (state.magDeltaG == null ? null : state.magDeltaG! * 100000),
      magXG: state.magXG,
      magYG: state.magYG,
      magZG: state.magZG,
      time: DateTime.now(),
    );
    final index = _sessions.indexWhere((s) => s.id == session.id);
    if (index < 0) return;
    final previous = _sessions[index];
    setState(() {
      final points = [
        ...previous.points.where((p) => p.cell != point.cell),
        point,
      ]..sort((a, b) => a.cell.compareTo(b.cell));
      _sessions[index] = SurveySession(
        id: previous.id,
        name: previous.name,
        startedAt: previous.startedAt,
        scanMode: previous.scanMode,
        points: points,
      );
      _grid[_selectedCell] = reading.toDouble();
      _rxGrid[_selectedCell] = point.rxExcessMv;
      _magGridNT[_selectedCell] = point.magDeltaNT;
      _occupied[_selectedCell] = true;
      _positiveHits[_selectedCell] = point.targetHit;
      _cellColors[_selectedCell] = sampleColor;
      final nextCell = _nextEmptyCell((_selectedCell + 1) % 64);
      if (nextCell != null) _selectedCell = nextCell;
    });
    await _persistSessions();
    HapticFeedback.selectionClick();
    unawaited(SystemSound.play(SystemSoundType.click));
    if (mounted) {
      _snack(
        _occupied.every((value) => value)
            ? 'Grid complete: all 64 cells have readings.'
            : 'Marked cell ${point.cell}; ready for cell ${_selectedCell + 1}.',
      );
    }
  }

  int? _nextEmptyCell(int start) {
    for (var offset = 0; offset < 64; offset++) {
      final cell = (start + offset) % 64;
      if (!_occupied[cell]) return cell;
    }
    return null;
  }

  Future<void> _selectSession(SurveySession? session) async {
    if (session == null) return;
    setState(() {
      _activeSessionId = session.id;
      _displaySessionId = session.id;
      _grid.fillRange(0, 64, 0);
      _rxGrid.fillRange(0, 64, null);
      _magGridNT.fillRange(0, 64, null);
      _occupied.fillRange(0, 64, false);
      _positiveHits.fillRange(0, 64, false);
      _cellColors.fillRange(0, 64, null);
      for (final point in session.points) {
        if (point.cell >= 1 && point.cell <= 64) {
          final i = point.cell - 1;
          _grid[i] = point.value.toDouble();
          _rxGrid[i] = point.rxExcessMv;
          _magGridNT[i] =
              point.magDeltaNT ??
              (point.magDeltaG == null ? null : point.magDeltaG! * 100000);
          _occupied[i] = true;
          _positiveHits[i] = point.targetHit;
          _cellColors[i] = _colorForHex(
            point.colorHex,
            fallback: session.scanMode == 'MANUAL_MAG'
                ? const Color(0xFF2EC4B6)
                : _teal,
          );
        }
      }
      _selectedCell = _nextEmptyCell(0) ?? 0;
    });
  }

  Future<void> _clearGrid() async {
    final session = _activeSession;
    if (session == null) {
      setState(() {
        _displaySessionId = null;
        _grid.fillRange(0, 64, 0);
        _rxGrid.fillRange(0, 64, null);
        _magGridNT.fillRange(0, 64, null);
        _occupied.fillRange(0, 64, false);
        _positiveHits.fillRange(0, 64, false);
        _cellColors.fillRange(0, 64, null);
      });
      return;
    }
    final index = _sessions.indexWhere((s) => s.id == session.id);
    if (index >= 0) {
      setState(
        () => _sessions[index] = SurveySession(
          id: session.id,
          name: session.name,
          startedAt: session.startedAt,
          scanMode: session.scanMode,
        ),
      );
    }
    setState(() {
      _grid.fillRange(0, 64, 0);
      _rxGrid.fillRange(0, 64, null);
      _magGridNT.fillRange(0, 64, null);
      _occupied.fillRange(0, 64, false);
      _positiveHits.fillRange(0, 64, false);
      _cellColors.fillRange(0, 64, null);
      _selectedCell = 0;
    });
    await _persistSessions();
  }

  Future<void> _exportSession(SurveySession session) async {
    final csv = _repository.toCsv(session);
    final file = File(
      '${Directory.systemTemp.path}/field-atlas-${session.id}.csv',
    );
    await file.writeAsBytes(utf8.encode(csv), flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/csv')],
        subject: session.name,
        title: 'Export survey CSV',
      ),
    );
  }

  Future<void> _exportKml(SurveySession session) async {
    if (session.points.isEmpty) {
      _snack('Mark at least one cell before exporting KML.');
      return;
    }
    final latitude = TextEditingController();
    final longitude = TextEditingController();
    final spacing = TextEditingController(text: '1.0');
    final bearing = TextEditingController(text: '90');
    String? errorText;
    final values = await showDialog<List<double>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, dialogSetState) => AlertDialog(
          title: const Text('KML grid coordinates'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Enter the WGS84 coordinates of the centre of cell 1. Grid positions are calculated from the spacing and column bearing below; no GPS fix is inferred from sensor readings.',
                ),
                TextField(
                  controller: latitude,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Cell 1 latitude (−90 to 90)',
                  ),
                ),
                TextField(
                  controller: longitude,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Cell 1 longitude (−180 to 180)',
                  ),
                ),
                TextField(
                  controller: spacing,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Grid spacing in metres',
                  ),
                ),
                TextField(
                  controller: bearing,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Column bearing from north (degrees)',
                  ),
                ),
                if (errorText != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      errorText!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              onPressed: () {
                final lat = double.tryParse(latitude.text.trim());
                final lon = double.tryParse(longitude.text.trim());
                final step = double.tryParse(spacing.text.trim());
                final heading = double.tryParse(bearing.text.trim());
                if (lat == null ||
                    lon == null ||
                    step == null ||
                    heading == null ||
                    !lat.isFinite ||
                    !lon.isFinite ||
                    !step.isFinite ||
                    !heading.isFinite ||
                    lat < -90 ||
                    lat > 90 ||
                    lon < -180 ||
                    lon > 180 ||
                    step <= 0 ||
                    step > 10000 ||
                    heading < 0 ||
                    heading >= 360) {
                  dialogSetState(
                    () => errorText = 'Enter valid coordinates, spacing (>0–10000 m), and bearing (0–<360°).',
                  );
                  return;
                }
                Navigator.pop(context, [lat, lon, step, heading]);
              },
              child: const Text('CREATE KML'),
            ),
          ],
        ),
      ),
    );
    latitude.dispose();
    longitude.dispose();
    spacing.dispose();
    bearing.dispose();
    if (values == null) return;
    try {
      final kml = _repository.toKml(
        session,
        originLatitude: values[0],
        originLongitude: values[1],
        gridSpacingMeters: values[2],
        gridBearingDegrees: values[3],
      );
      final file = File(
        '${Directory.systemTemp.path}/field-atlas-${session.id}.kml',
      );
      await file.writeAsBytes(utf8.encode(kml), flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile(file.path, mimeType: 'application/vnd.google-earth.kml+xml'),
          ],
          subject: session.name,
          title: 'Save survey KML',
        ),
      );
    } catch (error) {
      _snack('KML export failed: $error');
    }
  }

  Future<void> _deleteSession(SurveySession session) async {
    setState(() {
      _sessions.removeWhere((s) => s.id == session.id);
      if (_activeSessionId == session.id) _activeSessionId = null;
    });
    await _persistSessions();
  }

  Future<void> _persistSessions() async {
    final snapshot = List<SurveySession>.of(_sessions);
    await _repository.save(snapshot);
    unawaited(_syncSessions(snapshot));
  }

  Future<void> _syncSessions(List<SurveySession> sessions) async {
    if (!await _backend.isConfigured()) return;
    try {
      await _backend.sync(sessions, esp32DeviceId: _state?.deviceId);
    } catch (_) {
      // Local persistence remains authoritative when the optional backend is offline.
    }
  }

  Future<void> _setAcquisitionMode(String mode) async {
    if (!_connected) {
      _snack('Connect to the ESP32 before changing scan mode.');
      return;
    }
    if (mode != 'STANDARD' && mode != 'MANUAL_MAG') {
      _snack('Only STANDARD and MANUAL MAG are supported.');
      return;
    }
    try {
      await _client.setScanMode(mode);
    } catch (error) {
      _snack('$error');
    }
  }

  Future<void> _sendGain(double value) async {
    _beginSettingsEdit();
    setState(() => _gain = value);
    try {
      await _client.setGain(value);
    } catch (error) {
      _snack('$error');
    } finally {
      _resumeSettingsSyncSoon();
    }
  }

  Future<void> _sendThreshold(double value) async {
    _beginSettingsEdit();
    setState(() => _threshold = value.round());
    try {
      await _client.setThreshold(value.round());
    } catch (error) {
      _snack('$error');
    } finally {
      _resumeSettingsSyncSoon();
    }
  }

  Future<void> _sendAdsPga(int value) async {
    _beginSettingsEdit();
    setState(() => _adsPga = value);
    try {
      await _client.setAds1256Pga(value);
      _snack(
        'ADS1256 hardware PGA set to $value×. TX was disabled; ground-balance and teach samples again.',
      );
    } catch (error) {
      _snack('$error');
    } finally {
      _resumeSettingsSyncSoon();
    }
  }

  Future<void> _teachCurrentSample() async {
    final state = _state;
    if (!_connected || state == null || !state.supportsV83Settings) {
      _snack(
        'Connect to FieldAtlas v8.3.0 firmware to teach measured sample ranges.',
      );
      return;
    }
    if (state.profileId >= 11 ||
        state.scanMode != 'STANDARD' ||
        !state.txEnabled ||
        !state.receiverBaselineValid ||
        state.scanActive) {
      _snack(
        'Teaching needs a metal profile, STANDARD mode, TX on, a valid RX baseline, and no active survey.',
      );
      return;
    }
    try {
      await _client.teachCurrentSample();
      _snack(
        'Sample learned for ${state.profileName}. Repeat with real samples to widen the observed RX mV and available magnetic ΔnT bands.',
      );
    } catch (error) {
      _snack('Sample was not learned: $error');
    }
  }

  Future<void> _setTxEnabled(bool enabled) async {
    final state = _state;
    if (!_connected || state == null) return;
    if (_activeSession != null) {
      _snack('Stop the active survey before changing TX state.');
      return;
    }
    if (enabled && state.scanMode != 'STANDARD') {
      _snack('TX is locked off in MANUAL MAG mode.');
      return;
    }
    try {
      await _client.setTransmitter(enabled);
    } catch (error) {
      _snack('$error');
    }
  }

  Future<void> _sendTxDuty(double value) async {
    _beginSettingsEdit();
    setState(() => _txDuty = value);
    try {
      await _client.setTxDuty(value.round());
    } catch (error) {
      _snack('$error');
    } finally {
      _resumeSettingsSyncSoon();
    }
  }

  Future<void> _sendTxFrequency(double value) async {
    _beginSettingsEdit();
    setState(() => _txFrequency = value);
    try {
      await _client.setTxFrequency(value.round());
    } catch (error) {
      _snack('$error');
    } finally {
      _resumeSettingsSyncSoon();
    }
  }

  Future<void> _sendMagThreshold(double value) async {
    _beginSettingsEdit();
    setState(() => _magThreshold = value);
    try {
      await _client.setMagThreshold(value);
    } catch (error) {
      _snack('$error');
    } finally {
      _resumeSettingsSyncSoon();
    }
  }

  Future<void> _runCalibration({required bool magnetometerOnly}) async {
    final state = _state;
    if (!_connected || state == null || !state.supportsV82Settings) {
      _snack(
        'Connect to an ESP32 running Field Atlas firmware v8.2.0 or newer.',
      );
      return;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          magnetometerOnly ? 'Magnetometer baseline' : 'Ground balance',
        ),
        content: Text(
          magnetometerOnly
              ? 'Hold the scanner still in a clear area, away from metal and magnetic interference. The ESP32 will sample the detected magnetometer and restore the prior TX state.'
              : 'Hold the scanner still over representative ground, away from metal. When TX is ON, both RX and the detected magnetometer are calibrated; when TX is OFF, only the magnetometer is zeroed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('CALIBRATE'),
          ),
        ],
      ),
    );
    if (accepted != true) return;
    try {
      if (magnetometerOnly) {
        await _client.calibrateMagnetometer();
      } else {
        await _client.groundBalance();
      }
      _snack(
        'Calibration command accepted. Wait for the baseline-valid state to update.',
      );
    } catch (error) {
      _snack('$error');
    }
  }

  void _selectCell(TapDownDetails details) {
    final render = _gridKey.currentContext?.findRenderObject();
    if (render is! RenderBox) return;
    final local = render.globalToLocal(details.globalPosition);
    final size = render.size;
    final col = (local.dx / size.width * 8).floor().clamp(0, 7).toInt();
    final row = (local.dy / size.height * 8).floor().clamp(0, 7).toInt();
    setState(() => _selectedCell = row * 8 + col);
  }

  void _handleSurfaceScaleStart(ScaleStartDetails details) {
    _surfaceZoomStart = _surfaceZoom;
    _surfaceLastTwist = 0;
  }

  void _handleSurfaceScaleUpdate(ScaleUpdateDetails details) {
    setState(() {
      final yawDelta =
          details.focalPointDelta.dx * .009 +
          (details.rotation - _surfaceLastTwist);
      final yaw = _surfaceRotationY + yawDelta;
      _surfaceRotationY = math.atan2(math.sin(yaw), math.cos(yaw));
      _surfaceYawDegrees = (yaw * 180 / math.pi % 360 + 360) % 360;
      _surfaceRotationX += details.focalPointDelta.dy * .009;
      _surfaceRotationX %= math.pi * 2;
      _surfacePitchDegrees =
          (_surfaceRotationX * 180 / math.pi % 360 + 360) % 360;
      _surfaceZoom = (_surfaceZoomStart * details.scale)
          .clamp(.55, 1.8)
          .toDouble();
      _surfaceLastTwist = details.rotation;
    });
  }

  void _setSurfaceYaw(double degrees) {
    setState(() {
      _surfaceYawDegrees = degrees;
      _surfaceRotationY = degrees * math.pi / 180;
    });
  }

  void _setSurfacePitch(double degrees) {
    setState(() {
      _surfacePitchDegrees = degrees;
      _surfaceRotationX = degrees * math.pi / 180;
    });
  }

  void _setSurfacePreset(double pitchDegrees, double yawDegrees) {
    setState(() {
      _surfacePitchDegrees = pitchDegrees;
      _surfaceYawDegrees = yawDegrees;
      _surfaceRotationX = pitchDegrees * math.pi / 180;
      _surfaceRotationY = yawDegrees * math.pi / 180;
    });
  }

  void _zoomSurface(double delta) {
    setState(
      () => _surfaceZoom = (_surfaceZoom + delta).clamp(.55, 1.8).toDouble(),
    );
  }

  void _resetSurfaceView() {
    setState(() {
      _surfaceRotationX = .72;
      _surfaceRotationY = -.62;
      _surfaceYawDegrees = 324.5;
      _surfacePitchDegrees = 41.3;
      _surfaceZoom = 1;
    });
  }

  Widget _surveyLegend() {
    final dataLayer = _effectiveSurveyDataLayer;
    final magnetic = dataLayer == 2;
    final depth = dataLayer == 3;
    final depthValues = _validSurveyDepths;
    final depthMinimum = depthValues.isEmpty
        ? null
        : depthValues.reduce((a, b) => math.min(a, b).toDouble());
    final depthMaximum = depthValues.isEmpty
        ? null
        : depthValues.reduce((a, b) => math.max(a, b).toDouble());
    final title = switch (dataLayer) {
      1 => 'RX EXCESS (mV) · RELATIVE TO GRID MAX',
      2 => 'MAGNETOMETER ΔnT · SIGNED CHANGE',
      3 => 'EXPERIMENTAL CALIBRATED DEPTH · m',
      _ => 'RESPONSE INTENSITY (%)',
    };
    final paletteName = switch (_surveyPalette) {
      1 => 'IRONBOW',
      2 => 'JETMAP',
      3 => 'VIRIDIS',
      4 => 'INFERNO',
      5 => 'CIVIDIS',
      _ => 'ATLAS',
    };
    final colors = magnetic
        ? const [Color(0xFF4D8DFF), Color(0xFF174943), Color(0xFFFF655D)]
        : List<Color>.generate(
            7,
            (i) => SurveyPainter.paletteColor(_surveyPalette, i * 100 / 6),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          magnetic ? title : '$title · $paletteName',
          style: const TextStyle(
            color: Colors.white60,
            fontSize: 9,
            letterSpacing: .6,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          height: 9,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            gradient: LinearGradient(colors: colors),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              magnetic
                  ? 'NEGATIVE'
                  : depth && depthMinimum != null
                  ? '${depthMinimum.toStringAsFixed(2)} m'
                  : 'LOW',
              style: const TextStyle(color: Colors.white54, fontSize: 9),
            ),
            if (magnetic)
              const Text(
                'ZERO',
                style: TextStyle(color: Colors.white54, fontSize: 9),
              ),
            Text(
              magnetic
                  ? 'POSITIVE'
                  : depth && depthMaximum != null
                  ? '${depthMaximum.toStringAsFixed(2)} m'
                  : 'HIGH',
              style: const TextStyle(color: Colors.white54, fontSize: 9),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Container(width: 18, height: 3, color: _teal),
            const SizedBox(width: 5),
            const Text(
              'profile label',
              style: TextStyle(color: Colors.white60, fontSize: 9),
            ),
            const SizedBox(width: 14),
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: Color(0xFFFF5C5C),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            const Text(
              'response-hit flag',
              style: TextStyle(color: Colors.white60, fontSize: 9),
            ),
          ],
        ),
        if (_surface)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              depth
                  ? 'Drag/twist or set yaw/pitch 0–360°; pinch or zoom. Ten Z divisions split the available calibrated estimate range; not 1 m each or an exact 10 m measurement.'
                  : 'Drag/twist or set yaw and pitch from 0–360°. Pinch or use +/− to zoom. The 10×10×10 grid uses relative-response Z, not depth in metres.',
              style: const TextStyle(color: Colors.white54, fontSize: 9),
            ),
          ),
      ],
    );
  }

  void _snack(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  @override
  void dispose() {
    _settingsSyncTimer?.cancel();
    _telemetrySubscription?.cancel();
    _knownDepthController.dispose();
    unawaited(_client.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _scanPage(),
      _surveyPage(),
      _sessionsPage(),
      _profilesPage(),
      _settingsPage(),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'FIELD ATLAS',
              style: TextStyle(
                fontSize: 16,
                letterSpacing: 1.6,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'ANDROID COMPANION · v8.5.2',
              style: TextStyle(
                fontSize: 9,
                color: Colors.white54,
                letterSpacing: 1,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _connected ? 'Disconnect' : 'Load paired devices',
            onPressed: _busy
                ? null
                : (_connected ? _disconnect : _loadPairedDevices),
            icon: Icon(
              _connected
                  ? Icons.bluetooth_connected
                  : Icons.bluetooth_searching,
            ),
          ),
        ],
      ),
      body: SafeArea(child: pages[_tab]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (v) => setState(() => _tab = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.radar), label: 'SCAN'),
          NavigationDestination(icon: Icon(Icons.grid_on), label: 'SURVEY'),
          NavigationDestination(
            icon: Icon(Icons.folder_open),
            label: 'SESSIONS',
          ),
          NavigationDestination(
            icon: Icon(Icons.palette_outlined),
            label: 'PROFILES',
          ),
          NavigationDestination(icon: Icon(Icons.tune), label: 'SETTINGS'),
        ],
      ),
    );
  }

  Widget _scanPage() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 10,
                  color: _connected ? _teal : _copper,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _connectionLabel,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (_busy)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            if (!_connected) ...[
              if (_paired.isEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _busy ? null : _loadPairedDevices,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Load paired ESP32 devices'),
                  ),
                )
              else
                DropdownButton<String>(
                  isExpanded: true,
                  hint: const Text('Select paired scanner'),
                  value: _selectedAddress,
                  items: _paired
                      .map(
                        (d) => DropdownMenuItem(
                          value: d['address'],
                          child: Text(
                            '${d['name'] ?? 'Bluetooth device'} · ${d['address'] ?? ''}',
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (address) {
                    if (address != null) _connect(address);
                  },
                ),
            ],
            Text(
              'Device ${_state?.deviceId ?? '—'} · FW ${_state?.firmwareVersion ?? '—'} · MAG ${_state?.magSensor ?? '—'}',
              style: const TextStyle(color: Colors.white60, fontSize: 11),
            ),
            Text(
              'RX ${_state?.rxAdcSource ?? '—'} · ADS ${_state?.ads1256Available == true ? 'ready' : 'not detected'} · baseline ${_state?.receiverBaselineValid == true ? 'valid' : 'needed'}',
              style: const TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'LIVE RESPONSE',
                  style: TextStyle(
                    letterSpacing: 1.3,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'WAVE', label: Text('WAVE')),
                      ButtonSegment(value: 'BAR', label: Text('BAR')),
                      ButtonSegment(value: 'GAUGE', label: Text('GAUGE')),
                    ],
                    selected: {_displayView},
                    onSelectionChanged:
                        _connected && _state?.displayViewSupported == true
                        ? (selection) => _chooseDisplayView(selection.first)
                        : null,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _state?.displayViewSupported == true
                      ? 'TFT view sync is active · mode is saved on the scanner'
                      : 'Connect to v8.1.1+ firmware to control the TFT view',
                  style: const TextStyle(color: Colors.white54, fontSize: 10),
                ),
              ],
            ),
            SizedBox(
              height: 150,
              child: CustomPaint(
                painter: SignalPainter(
                  List<double>.of(_signalHistory),
                  mode: _displayView,
                  color: _profileColor,
                ),
                child: const SizedBox.expand(),
              ),
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 14,
              runSpacing: 8,
              children: [
                Text(
                  'Signal ${_state?.signalPct == null ? '—' : '${_state!.signalPct}%'}',
                ),
                Text(
                  'Anomaly ${_state?.anomalyPct == null ? '—' : '${_state!.anomalyPct}%'}',
                ),
                Text(
                  _state?.targetLocked == true
                      ? 'TARGET LOCK'
                      : _state?.targetHit == true
                      ? (_state?.scanMode == 'MANUAL_MAG'
                            ? 'UNSTABLE MAG HIT · LOCK WAITING'
                            : 'UNSTABLE HIT · LOCK WAITING')
                      : (_state?.scanMode == 'MANUAL_MAG'
                            ? 'MANUAL MAG SCAN'
                            : 'SCANNING'),
                  style: TextStyle(
                    color:
                        _state?.targetHit == true ||
                            _state?.targetLocked == true
                        ? _profileColor
                        : Colors.white60,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SCANNER CONTROLS',
              style: TextStyle(letterSpacing: 1.2, fontWeight: FontWeight.bold),
            ),
            Row(
              children: [
                const SizedBox(width: 56, child: Text('Gain')),
                Expanded(
                  child: Slider(
                    value: _gain.clamp(.25, 8).toDouble(),
                    min: .25,
                    max: 8,
                    divisions: 31,
                    label: '${_gain.toStringAsFixed(2)}×',
                    onChanged: (v) {
                      _beginSettingsEdit();
                      setState(() => _gain = v);
                    },
                    onChangeEnd: _sendGain,
                  ),
                ),
                Text('${_gain.toStringAsFixed(2)}×'),
              ],
            ),
            Row(
              children: [
                const SizedBox(width: 56, child: Text('RX mV')),
                Expanded(
                  child: Slider(
                    value: _threshold.toDouble().clamp(1, 3000).toDouble(),
                    min: 1,
                    max: 3000,
                    divisions: 2999,
                    label: '$_threshold',
                    onChanged: (v) {
                      _beginSettingsEdit();
                      setState(() => _threshold = v.round());
                    },
                    onChangeEnd: _sendThreshold,
                  ),
                ),
                Text('$_threshold'),
              ],
            ),
            const Text(
              'Digital response scaling is separate from analog MCP600 gain. Threshold is bounded by firmware.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'CURRENT PROFILE RESPONSE',
              style: TextStyle(letterSpacing: 1.1, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: _profileColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _state?.scanMode == 'MANUAL_MAG'
                        ? 'MAG-ONLY · ${_state?.mode ?? '—'}'
                        : '${_state?.profileName ?? '—'} · ${_state?.mode ?? '—'}',
                  ),
                ),
                Text(
                  _state?.scanMode == 'MANUAL_MAG'
                      ? 'not classified'
                      : '${_state?.similarityPct == null ? '—' : '${_state!.similarityPct}%'} match',
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Experimental signature match · not verified metal identification',
              style: TextStyle(color: _copper.withOpacity(.9), fontSize: 11),
            ),
            const SizedBox(height: 8),
            Text(
              _state?.sampleRangeValid == true &&
                      _state?.rxMinMv != null &&
                      _state?.rxMaxMv != null
                  ? 'Taught from ${_state!.sampleCount} real sample(s) · RX excess ${_state!.rxMinMv!.toStringAsFixed(1)}–${_state!.rxMaxMv!.toStringAsFixed(1)} mV at configured ${_state!.frequencyHz} Hz${_state!.magMinNT != null && _state!.magMaxNT != null ? ' · magnetic Δ ${_state!.magMinNT!.toStringAsFixed(1)}–${_state!.magMaxNT!.toStringAsFixed(1)} nT' : ' · magnetic band unavailable'}'
                  : 'No measured sample band for this profile yet. TX frequency is configured, not target-measured.',
              style: const TextStyle(color: Colors.white60, fontSize: 11),
            ),
            if (_state?.resistivityReference != null)
              Text(
                'Resistivity reference ${_state!.resistivityReference!.toStringAsFixed(2)} (metadata only; not measured)',
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              ),
            if (_state?.sampleRangeValid == true)
              Text(
                'Current response ${_state?.sampleRangeMatch == true ? 'is inside' : 'is outside'} the taught RX band${_state?.magDeltaNT == null ? '' : ' · magnetic context ${_state!.magDeltaNT!.toStringAsFixed(1)} nT'}',
                style: TextStyle(
                  color: _state?.sampleRangeMatch == true ? _teal : _copper,
                  fontSize: 10,
                ),
              ),
            const SizedBox(height: 6),
            Text(
              _liveDepthStatus,
              style: TextStyle(
                color: _liveDepthEstimate == null ? Colors.amberAccent : _teal,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            FilledButton.icon(
              onPressed:
                  _connected &&
                      _state?.supportsV83Settings == true &&
                      _state!.profileId < 11 &&
                      _state!.scanMode == 'STANDARD' &&
                      _state!.txEnabled &&
                      _state!.receiverBaselineValid &&
                      !_state!.scanActive
                  ? _teachCurrentSample
                  : null,
              icon: const Icon(Icons.science_outlined),
              label: const Text('TEACH ACTUAL SAMPLE'),
            ),
            const Text(
              'Hold a known sample in a consistent position. Repeated teaches expand the observed RX band; magnetic ΔnT is context, not a metal identifier.',
              style: TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _card(
        Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            Text('RX ${_state?.rxEnvelopeMv.toStringAsFixed(1) ?? '—'} mV'),
            Text('ΔRX ${_state?.rxExcessMv?.toStringAsFixed(1) ?? '—'} mV'),
            Text('ΔB ${_state?.magDeltaG?.toStringAsFixed(5) ?? '—'} G'),
            Text(
              'TX ${_state?.txEnabled == true ? 'ON' : 'OFF'} · ${_state?.frequencyHz ?? 0} Hz',
            ),
          ],
        ),
      ),
      const Padding(
        padding: EdgeInsets.only(top: 12),
        child: Text(
          'Any depth value is an empirical estimate from your own profile/setup calibration, shown only between consistent reference points. It is not a guaranteed physical measurement or a target-identity result.',
          style: TextStyle(color: Colors.white54, fontSize: 11),
        ),
      ),
    ],
  );

  Widget _acquisitionModeCard({bool sessionActive = false}) {
    const modes = ['STANDARD', 'MANUAL_MAG'];
    final selected = modes.contains(_state?.scanMode)
        ? _state!.scanMode
        : 'STANDARD';
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'ACQUISITION MODE',
            style: TextStyle(letterSpacing: 1.2, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'STANDARD', label: Text('STANDARD')),
              ButtonSegment(value: 'MANUAL_MAG', label: Text('MANUAL MAG')),
            ],
            selected: {selected},
            onSelectionChanged: _connected && !sessionActive
                ? (values) => _setAcquisitionMode(values.first)
                : null,
          ),
          const SizedBox(height: 8),
          const Text(
            'STANDARD uses TX plus conditioned MCP6002 receiver output through ADS1256 when detected (GPIO34 is fallback), with RM3100/MMC5983MA anomaly context. MANUAL MAG uses the available magnetometer only and forces TX off. Choose the mode before starting a survey.',
            style: TextStyle(color: Colors.white54, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _visualizerSettingsCard() {
    final scanMode = _activeSession?.scanMode ?? _state?.scanMode ?? 'STANDARD';
    final standard = scanMode != 'MANUAL_MAG';
    const paletteNames = [
      'Atlas',
      'Ironbow',
      'JetMap',
      'Viridis',
      'Inferno',
      'Cividis',
    ];
    const filterNames = [
      'All cells',
      'Target hits',
      'Above threshold',
      'Hits + threshold',
      'Depth estimates',
    ];
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'SURVEY VISUALIZER OPTIONS',
            style: TextStyle(letterSpacing: 1.2, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          const Text(
            'Set these once here; the Survey page stays focused on the 2D/3D view and scan controls.',
            style: TextStyle(color: Colors.white60, fontSize: 11),
          ),
          const SizedBox(height: 12),
          const Text(
            'DATA LAYER',
            style: TextStyle(color: _teal, fontSize: 11),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('Response %'),
                selected: _surveyDataLayer == 0,
                onSelected: (_) => setState(() => _surveyDataLayer = 0),
              ),
              ChoiceChip(
                label: const Text('RX excess mV'),
                selected: _surveyDataLayer == 1,
                onSelected: standard
                    ? (_) => setState(() => _surveyDataLayer = 1)
                    : null,
              ),
              ChoiceChip(
                label: const Text('Mag ΔnT'),
                selected: _surveyDataLayer == 2,
                onSelected: (_) => setState(() => _surveyDataLayer = 2),
              ),
              ChoiceChip(
                label: const Text('Calibrated depth (m)'),
                selected: _surveyDataLayer == 3,
                onSelected: (_) => setState(() => _surveyDataLayer = 3),
              ),
            ],
          ),
          if (_surveyDataLayer == 1)
            const Text(
              'RX excess is the measured layer; TX frequency/duty are setup metadata, not depth.',
              style: TextStyle(color: Colors.white54, fontSize: 10),
            ),
          if (_surveyDataLayer == 3)
            Text(
              'Only saved cells with stable TARGET LOCK, matching profile/setup calibration, and an in-range reading show metres. Current calibrated cells: ${_validSurveyDepths.length}/64. The ten grid bands divide the current estimated range; they are not fixed 1 m slices or a 10 m measurement.',
              style: const TextStyle(color: Colors.amberAccent, fontSize: 10),
            ),
          const SizedBox(height: 10),
          const Text('COLOR MAP', style: TextStyle(color: _teal, fontSize: 11)),
          if (_effectiveSurveyDataLayer == 2)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Signed magnetic ΔnT uses a fixed blue–neutral–red map so polarity remains visible.',
                style: TextStyle(color: Colors.white60, fontSize: 10),
              ),
            )
          else ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 7,
              runSpacing: 6,
              children: [
                for (var i = 0; i < paletteNames.length; i++)
                  ChoiceChip(
                    label: Text(paletteNames[i]),
                    selected: _surveyPalette == i,
                    onSelected: (_) => setState(() => _surveyPalette = i),
                  ),
              ],
            ),
            const Text(
              'JetMap is vivid but can exaggerate boundaries; Viridis/Cividis are better for comparing levels.',
              style: TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ],
          const SizedBox(height: 10),
          const Text(
            'CELL FILTER',
            style: TextStyle(color: _teal, fontSize: 11),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              for (var i = 0; i < filterNames.length; i++)
                ChoiceChip(
                  label: Text(filterNames[i]),
                  selected: _surveyLayerFilter == i,
                  onSelected: (_) => setState(() => _surveyLayerFilter = i),
                ),
            ],
          ),
          const Text(
            'In 3D, surface colors blend only across complete 2×2 groups that pass this filter. Empty or filtered-out cells remain blank.',
            style: TextStyle(color: Colors.white54, fontSize: 10),
          ),
          if (_surveyLayerFilter == 4) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 7,
              children: [
                ChoiceChip(
                  label: const Text('All estimated cells'),
                  selected: _surveyDepthBand < 0,
                  onSelected: (_) => setState(() => _surveyDepthBand = -1),
                ),
                ChoiceChip(
                  label: const Text('One depth band'),
                  selected: _surveyDepthBand >= 0,
                  onSelected: (_) => setState(() {
                    if (_surveyDepthBand < 0) _surveyDepthBand = 0;
                  }),
                ),
              ],
            ),
            if (_surveyDepthBand >= 0)
              Row(
                children: [
                  const Text('Depth band'),
                  Expanded(
                    child: Slider(
                      value: _surveyDepthBand.toDouble().clamp(0, 9).toDouble(),
                      min: 0,
                      max: 9,
                      divisions: 9,
                      label: _surveyDepthBandLabel(_surveyDepthBand),
                      onChanged: _validSurveyDepths.isEmpty
                          ? null
                          : (value) => setState(
                              () => _surveyDepthBand = value.round(),
                            ),
                    ),
                  ),
                  Text('${_surveyDepthBand + 1}/10'),
                ],
              ),
            Text(
              _validSurveyDepths.isEmpty
                  ? 'No saved cell has a stable lock and an in-range matching calibration yet.'
                  : _surveyDepthBand < 0
                  ? 'Showing every saved cell with a valid calibrated-depth estimate.'
                  : '${_surveyDepthBandLabel(_surveyDepthBand)} · equal display interval over this survey’s estimate span, not a guaranteed physical slice.',
              style: const TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ],
          if (_surveyLayerFilter == 2 || _surveyLayerFilter == 3)
            Row(
              children: [
                const Text('Min response'),
                Expanded(
                  child: Slider(
                    value: _surveyMinimumResponse,
                    min: 0,
                    max: 100,
                    divisions: 20,
                    label: '${_surveyMinimumResponse.round()}%',
                    onChanged: (value) =>
                        setState(() => _surveyMinimumResponse = value),
                  ),
                ),
                Text('${_surveyMinimumResponse.round()}%'),
              ],
            ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Contour lines'),
            subtitle: const Text(
              'Relative isolines; require 64 valid readings to interpolate',
              style: TextStyle(fontSize: 10),
            ),
            value: _surveyShowContours,
            onChanged: (value) =>
                setState(() => _surveyShowContours = value ?? false),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Highlight sharp local peaks'),
            subtitle: const Text(
              'Visual response heuristic, not an object edge',
              style: TextStyle(fontSize: 10),
            ),
            value: _surveyHighlightSharpPeaks,
            onChanged: (value) =>
                setState(() => _surveyHighlightSharpPeaks = value ?? false),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Manual “Soil moist” labels only'),
            subtitle: const Text(
              'Filters annotations; there is no soil-moisture sensor',
              style: TextStyle(fontSize: 10),
            ),
            value: _surveyMoistureLabelsOnly,
            onChanged: (value) =>
                setState(() => _surveyMoistureLabelsOnly = value ?? false),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Show four side-by-side 3D views'),
            subtitle: const Text(
              'Same measured surface at Front, Bottom, Left and Right angles',
              style: TextStyle(fontSize: 10),
            ),
            value: _surveySideBySide,
            onChanged: (value) =>
                setState(() => _surveySideBySide = value ?? false),
          ),
          const Divider(height: 20),
          const Text(
            '3D ORIENTATION & ZOOM',
            style: TextStyle(color: _teal, fontSize: 11),
          ),
          Row(
            children: [
              const SizedBox(width: 42, child: Text('Yaw')),
              Expanded(
                child: Slider(
                  value: _surfaceYawDegrees.clamp(0, 360).toDouble(),
                  min: 0,
                  max: 360,
                  divisions: 72,
                  label: '${_surfaceYawDegrees.round()}°',
                  onChanged: _setSurfaceYaw,
                ),
              ),
              SizedBox(
                width: 40,
                child: Text('${_surfaceYawDegrees.round()}°'),
              ),
            ],
          ),
          Row(
            children: [
              const SizedBox(width: 42, child: Text('Pitch')),
              Expanded(
                child: Slider(
                  value: _surfacePitchDegrees.clamp(0, 360).toDouble(),
                  min: 0,
                  max: 360,
                  divisions: 72,
                  label: '${_surfacePitchDegrees.round()}°',
                  onChanged: _setSurfacePitch,
                ),
              ),
              SizedBox(
                width: 40,
                child: Text('${_surfacePitchDegrees.round()}°'),
              ),
            ],
          ),
          Row(
            children: [
              const Text('Zoom'),
              IconButton(
                tooltip: 'Zoom out',
                onPressed: () => _zoomSurface(-.1),
                icon: const Icon(Icons.zoom_out),
              ),
              Expanded(
                child: Text(
                  '${_surfaceZoom.toStringAsFixed(1)}× · pinch on Survey',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white60, fontSize: 10),
                ),
              ),
              IconButton(
                tooltip: 'Zoom in',
                onPressed: () => _zoomSurface(.1),
                icon: const Icon(Icons.zoom_in),
              ),
              IconButton(
                tooltip: 'Reset 3D view',
                onPressed: _resetSurfaceView,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            children: [
              ActionChip(
                label: const Text('Front'),
                onPressed: () => _setSurfacePreset(35, 0),
              ),
              ActionChip(
                label: const Text('Bottom'),
                onPressed: () => _setSurfacePreset(215, 0),
              ),
              ActionChip(
                label: const Text('Left'),
                onPressed: () => _setSurfacePreset(35, 270),
              ),
              ActionChip(
                label: const Text('Right'),
                onPressed: () => _setSurfacePreset(35, 90),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'The 10×10×10 cube is a display lattice, not measured voxels. Default Z is relative signal; calibrated-depth mode uses operator estimates and ten equal bands over the observed range, not exact 1 m slices or 10 m.',
              style: TextStyle(color: Colors.amberAccent, fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }

  Widget _depthCalibrationCard() {
    final state = _state;
    final profileId = state == null ? null : _depthProfileId(state);
    final points = state == null
        ? const <DepthCalibrationSample>[]
        : _matchingDepthSamples(state);
    final featureValue = state == null ? null : _depthFeatureValue(state);
    final isMag = state?.scanMode == 'MANUAL_MAG';
    final featureName = isMag ? '|ΔnT|' : '|RX excess mV|';
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'TARGET-PROFILE DEPTH CALIBRATION',
            style: TextStyle(letterSpacing: 1.2, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 5),
          const Text(
            'Optional experimental calibration. Use the same physical target, target size/orientation, soil, sensor height, coil, and scanner settings at each known depth. Add at least two distinct readings; estimates are interpolated only inside that profile/setup range. No extrapolation or guaranteed physical accuracy.',
            style: TextStyle(color: Colors.white60, fontSize: 11),
          ),
          const SizedBox(height: 10),
          if (state == null)
            const Text(
              'Connect the scanner to choose a metal profile and capture reference readings.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            )
          else if (isMag) ...[
            const Text(
              'MANUAL MAG: choose the known reference-target profile. This selection is an operator label, not a magnetometer identification.',
              style: TextStyle(color: Colors.white54, fontSize: 10),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (var i = 0; i < 11; i++)
                  ChoiceChip(
                    label: Text(_profiles[i].name),
                    selected: _manualMagDepthProfileId == i,
                    onSelected: (_) =>
                        setState(() => _manualMagDepthProfileId = i),
                  ),
              ],
            ),
          ] else
            Text(
              'Active scanner profile: ${profileId == null ? 'unsupported / not a metal profile' : _profiles[profileId].name} · profile ID ${state.profileId}',
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
          const SizedBox(height: 8),
          Text(
            'Live calibration input: ${featureValue == null ? 'unavailable' : '$featureName ${featureValue.toStringAsFixed(2)}'} · ${state?.targetLocked == true ? 'TARGET LOCK' : 'target not locked'} · ${state?.scanMode ?? 'not connected'}',
            style: TextStyle(
              color: state?.targetLocked == true ? _teal : Colors.amberAccent,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _knownDepthController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Known reference depth (m)',
              hintText: 'Example: 0.30',
              border: OutlineInputBorder(),
              isDense: true,
              prefixIcon: Icon(Icons.straighten),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _canCaptureDepthReference
                  ? _captureDepthReference
                  : null,
              icon: const Icon(Icons.add_chart),
              label: const Text('SAVE LOCKED REFERENCE POINT'),
            ),
          ),
          Text(
            _depthCalibrationLoading
                ? 'Loading saved calibration…'
                : state == null
                ? 'Connect and hold the sensor over a known target.'
                : state.targetLocked
                ? 'Keep the target locked at this measured depth. Current setup key: ${_depthConfigurationKey(state)}'
                : 'Requires fresh telemetry, a valid baseline, and a stable TARGET LOCK before saving.',
            style: const TextStyle(color: Colors.white54, fontSize: 10),
          ),
          const SizedBox(height: 8),
          Text(
            'Matching saved references: ${points.length} · $featureName · ${profileId == null ? 'no active metal profile' : _profiles[profileId].name}',
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
          if (points.isNotEmpty) ...[
            for (final sample in points.reversed.take(6))
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  '${sample.featureValue.toStringAsFixed(2)} ${sample.featureName}  →  ${sample.depthMeters.toStringAsFixed(2)} m',
                  style: const TextStyle(fontSize: 11),
                ),
                subtitle: Text(
                  'Saved ${sample.capturedAt.toLocal().toString().split('.').first}',
                  style: const TextStyle(fontSize: 9),
                ),
                trailing: IconButton(
                  tooltip: 'Remove this reference',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _removeDepthReference(sample),
                  icon: const Icon(Icons.delete_outline, size: 19),
                ),
              ),
          ],
          const Text(
            'RX calibration is keyed to RX source, TX frequency/duty, digital gain and ADS1256 PGA. MAG calibration is keyed to sensor. Any other target, setup, baseline, orientation or ground can invalidate the estimate.',
            style: TextStyle(color: Colors.amberAccent, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _settingsPage() {
    final state = _state;
    final supports = state?.supportsV82Settings == true;
    final editable = _connected && supports && _activeSession == null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _visualizerSettingsCard(),
        const SizedBox(height: 12),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'PHONE LICENSE / DEVICE ID',
                style: TextStyle(
                  letterSpacing: 1.3,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                !_connected
                    ? 'Connect the ESP32 first. Then enter the license code generated by the backend.'
                    : 'ESP32 connected as ${state?.deviceId ?? 'unknown'}. Activate the backend-generated license to bind this phone to the scanner.',
                style: const TextStyle(color: Colors.white60, fontSize: 11),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _connected ? _activateBackendLicense : null,
                icon: const Icon(Icons.verified_user),
                label: const Text('ACTIVATE BACKEND LICENSE'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _depthCalibrationCard(),
        const SizedBox(height: 12),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'SCANNER SETTINGS',
                style: TextStyle(
                  letterSpacing: 1.3,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                state == null
                    ? 'Connect to the scanner to read its current settings.'
                    : supports
                    ? 'Connected to ${state.firmwareVersion}. Telemetry is authoritative; device-side button changes are reflected here.'
                    : 'Firmware ${state.firmwareVersion} lacks v8.3 features. Update the ESP32 for taught sample bands and ADS1256 hardware PGA controls.',
                style: const TextStyle(color: Colors.white60, fontSize: 11),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'TX TRANSMITTER',
                style: TextStyle(
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('TX ${state?.txEnabled == true ? 'ON' : 'OFF'}'),
                subtitle: Text(
                  !_connected || !supports
                      ? 'Connect to supported firmware to enable TX controls'
                      : _activeSession != null
                      ? 'Stop the active survey before changing TX state'
                      : state?.scanMode == 'MANUAL_MAG'
                      ? 'Locked off in MANUAL MAG mode'
                      : 'ESP32 output ${state?.txEnabled == true ? 'enabled' : 'disabled'} · ${state?.frequencyHz ?? 0} Hz · ${state?.dutyPct ?? 0}% duty',
                ),
                value: state?.txEnabled ?? false,
                onChanged: editable && state?.scanMode == 'STANDARD'
                    ? _setTxEnabled
                    : null,
              ),
              _settingSliderRow(
                label: 'Duty',
                value: _txDuty.clamp(1, 25).toDouble(),
                min: 1,
                max: 25,
                divisions: 24,
                valueLabel: '${_txDuty.round()}%',
                enabled: editable,
                onChanged: (v) {
                  _beginSettingsEdit();
                  setState(() => _txDuty = v);
                },
                onEnd: _sendTxDuty,
              ),
              _settingSliderRow(
                label: 'Frequency',
                value: _txFrequency.clamp(500, 50000).toDouble(),
                min: 500,
                max: 50000,
                divisions: 99,
                valueLabel: '${_txFrequency.round()} Hz',
                enabled: editable,
                onChanged: (v) {
                  _beginSettingsEdit();
                  setState(() => _txFrequency = v);
                },
                onEnd: _sendTxFrequency,
              ),
              const Text(
                'Changing TX frequency or duty turns TX off and invalidates the RX baseline; enable TX again and ground-balance before surveying. Firmware enforces 1–25% duty and 500–50,000 Hz.',
                style: TextStyle(color: Colors.white54, fontSize: 10),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'RX RECEIVER',
                style: TextStyle(
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                'Source ${state?.rxAdcSource ?? '—'} · ADS1256 ${state?.ads1256Available == true ? 'available' : 'not detected'} · RX ${state?.rxEnvelopeMv.toStringAsFixed(1) ?? '—'} mV · baseline ${state?.receiverBaselineValid == true ? 'valid' : 'required'}',
                style: const TextStyle(color: Colors.white60, fontSize: 11),
              ),
              _settingSliderRow(
                label: 'Gain',
                value: _gain.clamp(.25, 8).toDouble(),
                min: .25,
                max: 8,
                divisions: 31,
                valueLabel: '${_gain.toStringAsFixed(2)}×',
                enabled: _connected,
                onChanged: (v) {
                  _beginSettingsEdit();
                  setState(() => _gain = v);
                },
                onEnd: _sendGain,
              ),
              _settingSliderRow(
                label: 'Threshold',
                value: _threshold.clamp(1, 3000).toDouble(),
                min: 1,
                max: 3000,
                divisions: 2999,
                valueLabel: '$_threshold mV',
                enabled: _connected,
                onChanged: (v) {
                  _beginSettingsEdit();
                  setState(() => _threshold = v.round());
                },
                onEnd: _sendThreshold,
              ),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'ADS1256 hardware PGA',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                  DropdownButton<int>(
                    value: const {1, 2, 4, 8, 16, 32, 64}.contains(_adsPga)
                        ? _adsPga
                        : 1,
                    items: const [1, 2, 4, 8, 16, 32, 64]
                        .map(
                          (gain) => DropdownMenuItem(
                            value: gain,
                            child: Text('$gain×'),
                          ),
                        )
                        .toList(),
                    onChanged:
                        editable &&
                            state?.supportsV83Settings == true &&
                            state?.ads1256Available == true
                        ? (gain) {
                            if (gain != null) _sendAdsPga(gain);
                          }
                        : null,
                  ),
                ],
              ),
              Text(
                'Threshold is an RX response threshold in mV after digital scaling (${_gain.toStringAsFixed(2)}×); digital gain is not MCP6002 gain. PGA ${state?.ads1256Available == true ? 'is ADC hardware gain and changes input headroom' : 'requires a detected ADS1256'}. Changing PGA turns TX off and invalidates RX baselines and taught bands; re-balance and re-teach. Higher PGA reduces allowable ADC input before saturation.',
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'MAGNETOMETER & GROUND BALANCE',
                style: TextStyle(
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'Source ${state?.magSensor ?? '—'} · baseline ${state?.magBaselineValid == true ? 'valid' : 'required'} · ΔB ${state?.magDeltaG?.toStringAsFixed(5) ?? '—'} G · Δ ${state?.magDeltaNT?.toStringAsFixed(1) ?? '—'} nT',
                style: const TextStyle(color: Colors.white60, fontSize: 11),
              ),
              Text(
                'X ${state?.magXG?.toStringAsFixed(5) ?? '—'} G · Y ${state?.magYG?.toStringAsFixed(5) ?? '—'} G · Z ${state?.magZG?.toStringAsFixed(5) ?? '—'} G',
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              ),
              _settingSliderRow(
                label: 'MAG Δ',
                value: _magThreshold.clamp(.0005, 2).toDouble(),
                min: .0005,
                max: 2,
                divisions: 400,
                valueLabel: '${_magThreshold.toStringAsFixed(4)} G',
                enabled: editable,
                onChanged: (v) {
                  _beginSettingsEdit();
                  setState(() => _magThreshold = v);
                },
                onEnd: _sendMagThreshold,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: editable
                        ? () => _runCalibration(magnetometerOnly: false)
                        : null,
                    icon: const Icon(Icons.tune),
                    label: const Text('GROUND BALANCE'),
                  ),
                  OutlinedButton.icon(
                    onPressed:
                        editable && state?.magSensor.toLowerCase() != 'none'
                        ? () => _runCalibration(magnetometerOnly: true)
                        : null,
                    icon: const Icon(Icons.explore),
                    label: const Text('MAG ZERO'),
                  ),
                ],
              ),
              const Text(
                'Automatic sensor selection: RM3100 SPI is preferred; MMC5983MA is fallback. Ground balance uses 24 samples and saves baselines in ESP32 preferences. Keep the device still and away from metal; a poor baseline will bias subsequent readings.',
                style: TextStyle(color: Colors.white54, fontSize: 10),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'DEDICATED PHYSICAL MARK INPUT',
                style: TextStyle(
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 6),
              Text(
                'v8.2 uses ESP32 GPIO39 as an active-low MARK CELL button. GPIO39 is input-only and has no internal pull-up: install a normally-open pushbutton from GPIO39 to GND and an external 10 kΩ pull-up from GPIO39 to 3.3 V. Never connect 5 V. The app also provides its own MARK CELL control.',
                style: TextStyle(color: Colors.white60, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _settingSliderRow({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required String valueLabel,
    required bool enabled,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onEnd,
  }) => Row(
    children: [
      SizedBox(width: 76, child: Text(label)),
      Expanded(
        child: Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          label: valueLabel,
          onChanged: enabled ? onChanged : null,
          onChangeEnd: enabled ? onEnd : null,
        ),
      ),
      SizedBox(
        width: 68,
        child: Text(
          valueLabel,
          textAlign: TextAlign.end,
          style: const TextStyle(fontSize: 10),
        ),
      ),
    ],
  );

  SurveyPainter _buildSurveyPainter({
    required bool surface,
    double? rotationX,
    double? rotationY,
    double zoom = 1,
  }) => SurveyPainter(
    List<double>.of(_grid),
    List<bool>.of(_occupied),
    List<Color?>.of(_cellColors),
    _selectedCell,
    surface: surface,
    rotationX: rotationX ?? _surfaceRotationX,
    rotationY: rotationY ?? _surfaceRotationY,
    zoom: zoom,
    positiveHits: List<bool>.of(_positiveHits),
    layerFilter: _surveyLayerFilter,
    minimumResponse: _surveyMinimumResponse,
    rxExcessMv: List<double?>.of(_rxGrid),
    magDeltaNT: List<double?>.of(_magGridNT),
    depthValuesMeters: _surveyDepthValues,
    depthBandFilter: _surveyDepthBand,
    profileLabels: _profileLabelGrid,
    dataLayer: _effectiveSurveyDataLayer,
    palette: _surveyPalette,
    showContours: _surveyShowContours,
    highlightSharpPeaks: _surveyHighlightSharpPeaks,
    moistureLabelsOnly: _surveyMoistureLabelsOnly,
    livePreviewValue: _livePreviewValue,
    livePreviewHit: _livePreviewValue != null && _state?.targetHit == true,
    livePreviewProfileColor: _livePreviewProfileColor,
  );

  Widget _surfaceMiniView(String label, double pitch, double yaw) => Expanded(
    child: Column(
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 9,
            fontWeight: FontWeight.bold,
          ),
        ),
        Expanded(
          child: CustomPaint(
            painter: _buildSurveyPainter(
              surface: true,
              rotationX: pitch * math.pi / 180,
              rotationY: yaw * math.pi / 180,
              zoom: .72,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ],
    ),
  );

  Widget _surveyPage() {
    final session = _activeSession;
    final dataLayer = _effectiveSurveyDataLayer;
    final depthValues = _surveyDepthValues;
    final measuredCount = List<int>.generate(64, (i) => i)
        .where(
          (i) =>
              _occupied[i] &&
              (dataLayer == 0 ||
                  (dataLayer == 1
                      ? _rxGrid[i] != null
                      : dataLayer == 2
                      ? _magGridNT[i] != null
                      : depthValues[i] != null)),
        )
        .length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _acquisitionModeCard(sessionActive: session != null),
        const SizedBox(height: 12),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'CELL SURVEY',
                      style: TextStyle(
                        letterSpacing: 1.3,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('2D')),
                      ButtonSegment(value: true, label: Text('3D')),
                    ],
                    selected: {_surface},
                    onSelectionChanged: (s) =>
                        setState(() => _surface = s.first),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                session == null
                    ? (_state?.scanMode == 'STANDARD'
                          ? 'Standard TX/RX grid capture · choose STANDARD before starting'
                          : 'Magnetometer-only grid capture · choose MANUAL MAG before starting')
                    : '${session.name} · ${session.scanMode}',
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              const SizedBox(height: 10),
              DropdownButton<int>(
                isExpanded: true,
                value: _cellProfileChoice,
                hint: const Text('Select cell label'),
                items: [
                  DropdownMenuItem(
                    value: -1,
                    child: Text(
                      _state?.scanMode == 'MANUAL_MAG'
                          ? 'Magnetometer-only · no metal profile'
                          : 'Current STANDARD profile · ${_state?.profileName ?? 'unavailable'}',
                    ),
                  ),
                  const DropdownMenuItem(
                    value: -2,
                    child: Text('Live classifier match (if available)'),
                  ),
                  const DropdownMenuItem(
                    value: -3,
                    child: Text('No profile label'),
                  ),
                  for (var i = 0; i < _profiles.length; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Text('Manually label · ${_profiles[i].name}'),
                    ),
                ],
                onChanged: session == null
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() => _cellProfileChoice = value);
                        }
                      },
              ),
              const Text(
                'Selection applies to marked cells until changed. Manual labels are annotations, not verified metal identification.',
                style: TextStyle(color: Colors.white54, fontSize: 10),
              ),
              Text(
                'Selected display layer · $measuredCount/64 valid readings. Color map, filters, checkboxes and 3D presets are in Settings.',
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => setState(() => _tab = 4),
                  icon: const Icon(Icons.tune, size: 18),
                  label: const Text('VISUALIZER OPTIONS · SETTINGS'),
                ),
              ),
              Text(
                'Scanner response-hit flags: ${List.generate(64, (i) => _occupied[i] && _positiveHits[i]).where((hit) => hit).length}. Firmware sets these from RX or magnetic thresholds; they do not confirm metal, rock, tunnel, or void.',
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              ),
              const SizedBox(height: 8),
              Text(
                session == null
                    ? (_state?.markEventCounter == null
                          ? 'ESP32 MARK: needs v8.1.2+ firmware; use the app mark control or install v8.2 GPIO39 hardware for a separate MARK button.'
                          : 'ESP32 MARK: start a scan to arm the dedicated GPIO39 button; NEXT long-press remains available on older wiring.')
                    : (!_connected
                          ? 'Bluetooth disconnected; reconnect to arm physical MARK.'
                          : _state?.markEventCounter == null
                          ? 'Physical MARK unavailable on this firmware; use the app MARK CELL button.'
                          : 'ESP32 MARK armed: press the dedicated GPIO39 MARK button; the selected cell is saved and advances to the next vacant cell.'),
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 300,
                child: GestureDetector(
                  key: _gridKey,
                  onTapDown: _surface ? null : _selectCell,
                  onScaleStart: _surface ? _handleSurfaceScaleStart : null,
                  onScaleUpdate: _surface ? _handleSurfaceScaleUpdate : null,
                  child: CustomPaint(
                    painter: _buildSurveyPainter(
                      surface: _surface,
                      zoom: _surfaceZoom,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              if (_surface && _surveySideBySide)
                SizedBox(
                  height: 145,
                  child: Row(
                    children: [
                      _surfaceMiniView('FRONT', 35, 0),
                      _surfaceMiniView('BOTTOM', 215, 0),
                      _surfaceMiniView('LEFT', 35, 270),
                      _surfaceMiniView('RIGHT', 35, 90),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              _surveyLegend(),
              const SizedBox(height: 8),
              Text(
                'Cell ${_selectedCell + 1} · ${_occupied[_selectedCell] ? '${_grid[_selectedCell].toStringAsFixed(0)}% saved' : 'empty'}${_livePreviewValue == null ? '' : ' · LIVE $_livePreviewValue% (not saved)'} · ${_occupied.where((v) => v).length}/64 marked',
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: session == null
                        ? _startSession
                        : (_state == null ? null : _markSample),
                    icon: Icon(
                      session == null
                          ? Icons.radar
                          : Icons.check_circle_outline,
                    ),
                    label: Text(
                      session == null
                          ? 'START SCAN'
                          : (_occupied[_selectedCell]
                                ? 'UPDATE CELL'
                                : 'MARK CELL'),
                    ),
                  ),
                  if (session != null)
                    OutlinedButton.icon(
                      onPressed: _stopSession,
                      icon: const Icon(Icons.stop),
                      label: const Text('STOP SCAN'),
                    ),
                  if (session == null && _state?.scanMode == 'MANUAL_MAG')
                    OutlinedButton.icon(
                      onPressed: () => _setAcquisitionMode('STANDARD'),
                      icon: const Icon(Icons.radar),
                      label: const Text('RETURN TO STANDARD'),
                    ),
                  OutlinedButton.icon(
                    onPressed: _clearGrid,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('CLEAR GRID'),
                  ),
                  if (session != null)
                    OutlinedButton.icon(
                      onPressed: () => _exportSession(session),
                      icon: const Icon(Icons.ios_share),
                      label: const Text('EXPORT CSV'),
                    ),
                  if (session != null)
                    OutlinedButton.icon(
                      onPressed: () => _exportKml(session),
                      icon: const Icon(Icons.map_outlined),
                      label: const Text('SAVE / SHARE KML'),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'LIVE SAMPLE',
                style: TextStyle(
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _state?.scanMode == 'MANUAL_MAG'
                    ? 'Mag response ${_state?.signalPct == null ? '—' : '${_state!.signalPct}%'} · ΔB ${_state?.magDeltaG?.toStringAsFixed(5) ?? '—'} G · ${_state?.magSensor ?? 'sensor unavailable'}'
                    : 'TX/RX response ${_state?.signalPct == null ? '—' : '${_state!.signalPct}%'} · RX ${_state?.rxEnvelopeMv.toStringAsFixed(1) ?? '—'} mV · ΔRX ${_state?.rxExcessMv?.toStringAsFixed(1) ?? '—'} mV · ${_state?.rxAdcSource ?? 'ADC'}',
              ),
              const SizedBox(height: 6),
              Text(
                _state?.scanMode == 'MANUAL_MAG'
                    ? 'Manual scan ${_state?.manualScanActive == true ? 'ACTIVE' : 'STOPPED'} · MAG baseline ${_state?.magBaselineValid == true ? 'valid' : 'required'}'
                    : 'TX ${_state?.txEnabled == true ? 'ON' : 'OFF'} · RX baseline ${_state?.receiverBaselineValid == true ? 'valid' : 'required'} · sample ${_state?.rxReadingValid == true ? 'valid' : 'waiting'}',
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
              const SizedBox(height: 6),
              const Text(
                'Place the sensor over the selected cell, then press MARK CELL; the app saves the measurement and selects the next vacant cell. KML export requires a manually entered cell-1 WGS84 coordinate and grid geometry. STANDARD records RX/ADC and profile context; MANUAL MAG records magnetic response only. Neither is verified material identification.',
                style: TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text(
            'Default 3D response/RX/MAG layers show relative response, not physical depth or object shape. The optional depth layer uses only saved stable-lock cells with matching in-range operator calibration; it is experimental, not validated, and its ten display bands are not a guaranteed 10 m or 1 m per band. MMC5983MA/RM3100 measure magnetic-field changes, not non-ferrous identity; the firmware TARGET HIT flag is experimental.',
            style: TextStyle(color: Colors.white54, fontSize: 11),
          ),
        ),
      ],
    );
  }

  Widget _sessionsPage() {
    if (_sessions.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.folder_open, size: 42, color: _teal),
              const SizedBox(height: 12),
              const Text('No saved survey sessions'),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _startSession,
                icon: const Icon(Icons.add),
                label: const Text('START A SURVEY'),
              ),
            ],
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'SAVED ON THIS PHONE',
                style: TextStyle(
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: _startSession,
              icon: const Icon(Icons.add),
              label: const Text('NEW'),
            ),
          ],
        ),
        const Text(
          'Sessions are stored locally in app preferences and are not uploaded.',
          style: TextStyle(color: Colors.white54, fontSize: 11),
        ),
        const SizedBox(height: 10),
        for (final session in _sessions)
          _card(
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(session.name),
              subtitle: Text(
                '${session.points.length}/64 cells · ${session.scanMode} · ${session.startedAt.toLocal()}',
              ),
              onTap: () {
                setState(() => _tab = 1);
                _selectSession(session);
              },
              trailing: PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'export') _exportSession(session);
                  if (value == 'kml') _exportKml(session);
                  if (value == 'delete') _deleteSession(session);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'export', child: Text('Export CSV')),
                  PopupMenuItem(value: 'kml', child: Text('Save / share KML')),
                  PopupMenuItem(value: 'delete', child: Text('Delete session')),
                ],
                child: const Icon(Icons.more_vert),
              ),
            ),
          ),
      ],
    );
  }

  Widget _profilesPage() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'REGISTERED PROFILE PALETTE',
              style: TextStyle(letterSpacing: 1.2, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text(
              'Firmware profiles and experimental matches do not confirm material identity. Mineral rock/soil entries are manual survey annotations only; firmware does not automatically detect or classify them.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
            const SizedBox(height: 12),
            for (final group in [
              'NON-FERROUS',
              'FERROUS',
              'GROUND',
              'VOID TEST',
              'GEOLOGY ANNOTATION',
            ]) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Text(
                  group,
                  style: const TextStyle(
                    color: _teal,
                    fontSize: 11,
                    letterSpacing: 1.4,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              for (var i = 0; i < _profiles.length; i++)
                if (_profiles[i].category == group) _profileRow(i),
            ],
          ],
        ),
      ),
    ],
  );

  Widget _profileRow(int index) {
    final profile = _profiles[index];
    final active =
        _state?.profileName.toLowerCase() == profile.name.toLowerCase();
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: active
            ? profile.color.withOpacity(.16)
            : Colors.white.withOpacity(.025),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: active ? profile.color.withOpacity(.6) : Colors.white10,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 13,
            height: 13,
            decoration: BoxDecoration(
              color: profile.color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(profile.name)),
          if (active)
            const Text(
              'ACTIVE',
              style: TextStyle(color: _teal, fontSize: 10, letterSpacing: 1),
            ),
          if (_state?.classifiedProfileId == index)
            const Text(
              'MATCH',
              style: TextStyle(color: _copper, fontSize: 10, letterSpacing: 1),
            ),
        ],
      ),
    );
  }

  Widget _card(Widget child) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: _panel,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Colors.white10),
    ),
    child: child,
  );
}
